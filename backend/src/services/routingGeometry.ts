const MAX_GEOMETRY_GAP_KM = 5;

export function haversineDistanceKm([lon1, lat1]: [number, number], [lon2, lat2]: [number, number]): number {
  const toRadians = Math.PI / 180;
  const deltaLat = (lat2 - lat1) * toRadians;
  const deltaLon = (lon2 - lon1) * toRadians;
  const a = Math.sin(deltaLat / 2) ** 2 +
    Math.cos(lat1 * toRadians) * Math.cos(lat2 * toRadians) * Math.sin(deltaLon / 2) ** 2;
  return 6371 * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

export function isValidGeometry(coordinates: unknown): coordinates is [number, number][] {
  if (!Array.isArray(coordinates) || coordinates.length < 2) return false;

  let hasMovement = false;
  let previous: [number, number] | undefined;
  for (const point of coordinates) {
    if (
      !Array.isArray(point) ||
      point.length < 2 ||
      typeof point[0] !== 'number' ||
      typeof point[1] !== 'number' ||
      !Number.isFinite(point[0]) ||
      !Number.isFinite(point[1]) ||
      point[0] < -180 ||
      point[0] > 180 ||
      point[1] < -90 ||
      point[1] > 90
    ) {
      return false;
    }

    const coordinate: [number, number] = [point[0], point[1]];
    if (previous) {
      const segmentDistanceKm = haversineDistanceKm(previous, coordinate);
      if (segmentDistanceKm === 0 || segmentDistanceKm > MAX_GEOMETRY_GAP_KM) return false;
      hasMovement = true;
    }
    previous = coordinate;
  }
  return hasMovement;
}

export function geometryDistanceKm(coordinates: [number, number][]): number {
  return coordinates.slice(1).reduce(
    (total, point, index) => total + haversineDistanceKm(coordinates[index], point),
    0,
  );
}

export function geometryFingerprint(coordinates: [number, number][]): string {
  const samples = Array.from({ length: Math.min(12, coordinates.length) }, (_, index) => {
    const coordinateIndex = Math.round(index * (coordinates.length - 1) / (Math.min(12, coordinates.length) - 1));
    const [longitude, latitude] = coordinates[coordinateIndex];
    return `${longitude.toFixed(4)},${latitude.toFixed(4)}`;
  });
  const reversed = [...samples].reverse();
  return samples.join(';') < reversed.join(';') ? samples.join(';') : reversed.join(';');
}

