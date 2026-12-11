import 'dart:convert';
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../theme/design_tokens.dart';
import 'package:provider/provider.dart';
import '../services/auth_service.dart';
import '../services/theme_service.dart';
import '../services/api_service.dart';
import '../services/unit_preferences.dart';
import '../widgets/main_tab_scope.dart';

part 'profile_view.dart';
part 'profile_measurements.dart';
part 'profile_widgets.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _heightController = TextEditingController();
  final _weightController = TextEditingController();
  final _profileFormKey = GlobalKey<FormState>();
  bool _profileLoadStarted = false;
  bool _profileLoading = false;
  bool _profileLoaded = false;
  bool _profileSaving = false;
  bool _isEditingMeasurements = false;
  String _savedHeight = '';
  String _savedWeight = '';
  double? _draftHeightCm;
  double? _draftWeightKg;
  UnitSystem? _renderedUnitSystem;
  String? _profileError;
  final _imagePicker = ImagePicker();
  Uint8List? _profilePhotoBytes;
  bool _photoSaving = false;
  Timer? _profileSyncTimer;
  bool _profileRefreshInFlight = false;

  String _formatMeasurement(double? value, {required int decimals}) {
    if (value == null) return '';
    final fixed = value.toStringAsFixed(decimals);
    if (fixed.contains('.')) {
      final trimmed =
          fixed.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
      return trimmed;
    }
    return fixed;
  }

  void _syncControllersToDraft(UnitPreferences units) {
    _heightController.text = _formatMeasurement(
      _draftHeightCm == null ? null : units.heightFromCm(_draftHeightCm!),
      decimals: units.isImperial ? 2 : 1,
    );
    _weightController.text = _formatMeasurement(
      _draftWeightKg == null ? null : units.weightFromKg(_draftWeightKg!),
      decimals: 1,
    );
    _renderedUnitSystem = units.system;
  }

  Future<void> _editProfileName(AuthService authService) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _EditProfileNameDialog(
        initialName: authService.name ?? '',
        onSave: authService.updateProfileName,
      ),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile name updated.')),
      );
    }
  }

  Future<void> _changeProfilePhoto() async {
    try {
      final image = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 80,
      );
      if (image == null || !mounted) return;

      final bytes = await image.readAsBytes();
      if (bytes.length > 2500000) {
        throw Exception('Choose a photo smaller than 2.5 MB.');
      }

      final extension = image.name.split('.').last.toLowerCase();
      final mimeType = image.mimeType ??
          switch (extension) {
            'png' => 'image/png',
            'webp' => 'image/webp',
            _ => 'image/jpeg',
          };
      if (!{'image/jpeg', 'image/png', 'image/webp'}.contains(mimeType)) {
        throw Exception('Choose a JPEG, PNG, or WebP image.');
      }
      final photoData = 'data:$mimeType;base64,${base64Encode(bytes)}';

      setState(() => _photoSaving = true);
      final profile = await ApiService.updateProfilePhoto(photoData);
      final savedPhotoData = profile['photoData'];
      if (savedPhotoData is! String || !savedPhotoData.contains(',')) {
        throw Exception('The server returned an invalid profile photo.');
      }
      if (!mounted) return;
      setState(() {
        _profilePhotoBytes = base64Decode(savedPhotoData.split(',').last);
        _photoSaving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile photo updated.')),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _photoSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final units = Provider.of<UnitPreferences>(context);
    if (_renderedUnitSystem != units.system) {
      _syncControllersToDraft(units);
    }
    final active = MainTabScope.maybeOf(context)?.isActive(3) ?? true;
    if (!active) {
      _profileSyncTimer?.cancel();
      _profileSyncTimer = null;
      return;
    }
    if (!_profileLoadStarted &&
        Provider.of<AuthService>(context).isAuthenticated) {
      _profileLoadStarted = true;
      _loadMeasurements();
    }
    if (Provider.of<AuthService>(context).isAuthenticated) {
      _profileSyncTimer ??= Timer.periodic(
        const Duration(seconds: 5),
        (_) => _refreshProfileFromServer(),
      );
    }
  }

  Future<void> _refreshProfileFromServer() async {
    if (!mounted ||
        _profileRefreshInFlight ||
        _profileLoading ||
        _profileSaving ||
        _photoSaving ||
        _isEditingMeasurements) {
      return;
    }

    _profileRefreshInFlight = true;
    try {
      final profile = await ApiService.refreshProfileIfChanged();
      if (profile == null || !mounted) return;

      final name = profile['name'];
      if (name is String && name.trim().isNotEmpty) {
        await context.read<AuthService>().syncProfileNameFromServer(name);
      }
      if (!mounted) return;

      final height = profile['heightCm']?.toString() ?? '';
      final weight = profile['weightKg']?.toString() ?? '';
      final photoData = profile['photoData'];
      final photoBytes = photoData is String && photoData.contains(',')
          ? base64Decode(photoData.split(',').last)
          : null;
      _savedHeight = height;
      _savedWeight = weight;
      _draftHeightCm = double.tryParse(height);
      _draftWeightKg = double.tryParse(weight);
      _syncControllersToDraft(context.read<UnitPreferences>());
      setState(() {
        _profilePhotoBytes = photoBytes;
        _profileLoaded = true;
        _profileError = null;
      });
    } catch (error) {
      debugPrint('Could not sync profile updates: $error');
    } finally {
      _profileRefreshInFlight = false;
    }
  }

  Future<void> _loadMeasurements() async {
    setState(() => _profileLoading = true);
    try {
      final profile = await ApiService.getProfile();
      if (!mounted) return;
      _savedHeight = profile['heightCm']?.toString() ?? '';
      _savedWeight = profile['weightKg']?.toString() ?? '';
      _draftHeightCm = double.tryParse(_savedHeight);
      _draftWeightKg = double.tryParse(_savedWeight);
      final photoData = profile['photoData'];
      if (photoData is String && photoData.contains(',')) {
        _profilePhotoBytes = base64Decode(photoData.split(',').last);
      }
      if (mounted) {
        final units = context.read<UnitPreferences>();
        _syncControllersToDraft(units);
      }
      setState(() {
        _profileError = null;
        _profileLoaded = true;
        _profileLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _profileError = error.toString().replaceFirst('Exception: ', '');
        _profileLoaded = false;
        _profileLoading = false;
      });
    }
  }

  Future<void> _saveMeasurements() async {
    if (!_profileFormKey.currentState!.validate()) return;
    setState(() {
      _profileSaving = true;
      _profileError = null;
    });
    try {
      final saved = await ApiService.updateProfile(
        heightCm: _draftHeightCm,
        weightKg: _draftWeightKg,
      );
      if (!mounted) return;
      _savedHeight = saved['heightCm']?.toString() ?? '';
      _savedWeight = saved['weightKg']?.toString() ?? '';
      _draftHeightCm = double.tryParse(_savedHeight);
      _draftWeightKg = double.tryParse(_savedWeight);
      if (mounted) {
        final units = context.read<UnitPreferences>();
        _syncControllersToDraft(units);
      }
      setState(() {
        _profileSaving = false;
        _isEditingMeasurements = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _profileSaving = false;
        _profileError = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _clearMeasurements() async {
    setState(() {
      _profileSaving = true;
      _profileError = null;
    });
    try {
      await ApiService.updateProfile(heightCm: null, weightKg: null);
      if (!mounted) return;
      _savedHeight = '';
      _savedWeight = '';
      _draftHeightCm = null;
      _draftWeightKg = null;
      _heightController.clear();
      _weightController.clear();
      setState(() {
        _profileSaving = false;
        _isEditingMeasurements = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _profileSaving = false;
        _profileError = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _changeUnitSystem(UnitSystem system) async {
    try {
      await context.read<UnitPreferences>().setSystem(system);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save measurement units: $error')),
      );
    }
  }

  @override
  void dispose() {
    _profileSyncTimer?.cancel();
    _heightController.dispose();
    _weightController.dispose();
    super.dispose();
  }

  void _beginEditingMeasurements() => setState(() {
        _profileError = null;
        _isEditingMeasurements = true;
      });

  void _cancelEditingMeasurements() {
    _draftHeightCm = double.tryParse(_savedHeight);
    _draftWeightKg = double.tryParse(_savedWeight);
    final units = context.read<UnitPreferences>();
    _syncControllersToDraft(units);
    setState(() {
      _profileError = null;
      _isEditingMeasurements = false;
    });
  }

  String? _validateMeasurement(
    String? value, {
    required String unit,
  }) {
    if (!_isEditingMeasurements || value == null || value.trim().isEmpty) {
      return null;
    }
    final measurement = double.tryParse(value.trim());
    if (measurement == null || !measurement.isFinite) {
      return 'Enter a valid number in $unit.';
    }
    if (measurement <= 0) {
      return 'Enter a positive value in $unit.';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => _buildProfileScreen(context);
}
