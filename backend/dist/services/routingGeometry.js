const MAX_GEOMETRY_GAP_KM = 5;
export function haversineDistanceKm([lon1, lat1], [lon2, lat2]) {
    const toRadians = Math.PI / 180;
    const deltaLat = (lat2 - lat1) * toRadians;
    const deltaLon = (lon2 - lon1) * toRadians;
    const a = Math.sin(deltaLat / 2) ** 2 +
        Math.cos(lat1 * toRadians) * Math.cos(lat2 * toRadians) * Math.sin(deltaLon / 2) ** 2;
    return 6371 * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}
export function isValidGeometry(coordinates) {
    if (!Array.isArray(coordinates) || coordinates.length < 2)
        return false;
    let hasMovement = false;
    let previous;
    for (const point of coordinates) {
        if (!Array.isArray(point) ||
            point.length < 2 ||
            typeof point[0] !== 'number' ||
            typeof point[1] !== 'number' ||
            !Number.isFinite(point[0]) ||
            !Number.isFinite(point[1]) ||
            point[0] < -180 ||
            point[0] > 180 ||
            point[1] < -90 ||
            point[1] > 90) {
            return false;
        }
        const coordinate = [point[0], point[1]];
        if (previous) {
            const segmentDistanceKm = haversineDistanceKm(previous, coordinate);
            if (segmentDistanceKm === 0 || segmentDistanceKm > MAX_GEOMETRY_GAP_KM)
                return false;
            hasMovement = true;
        }
        previous = coordinate;
    }
    return hasMovement;
}
export function geometryDistanceKm(coordinates) {
    return coordinates.slice(1).reduce((total, point, index) => total + haversineDistanceKm(coordinates[index], point), 0);
}
export function geometryFingerprint(coordinates) {
    const samples = Array.from({ length: Math.min(12, coordinates.length) }, (_, index) => {
        const coordinateIndex = Math.round(index * (coordinates.length - 1) / (Math.min(12, coordinates.length) - 1));
        const [longitude, latitude] = coordinates[coordinateIndex];
        return `${longitude.toFixed(4)},${latitude.toFixed(4)}`;
    });
    const reversed = [...samples].reverse();
    return samples.join(';') < reversed.join(';') ? samples.join(';') : reversed.join(';');
}
/** Compare paths by distance along the geometry, independent of vertex density or direction. */
export function geometriesOverlap(a, b) {
    const covered = (source, other) => {
        const total = geometryDistanceKm(source);
        let hits = 0;
        let segment = 1;
        let preceding = 0;
        for (let index = 0; index < 40; index++) {
            const distance = total * (index + 0.5) / 40;
            while (segment < source.length - 1 && preceding + haversineDistanceKm(source[segment - 1], source[segment]) < distance) {
                preceding += haversineDistanceKm(source[segment - 1], source[segment]);
                segment++;
            }
            const start = source[segment - 1], end = source[segment];
            const fraction = (distance - preceding) / haversineDistanceKm(start, end);
            const point = [start[0] + (end[0] - start[0]) * fraction, start[1] + (end[1] - start[1]) * fraction];
            const lonScale = Math.cos(point[1] * Math.PI / 180);
            if (other.slice(1).some((to, edge) => {
                const from = other[edge];
                const dx = (to[0] - from[0]) * lonScale, dy = to[1] - from[1];
                const px = (point[0] - from[0]) * lonScale, py = point[1] - from[1];
                const lengthSquared = dx * dx + dy * dy;
                const t = lengthSquared === 0 ? 0 : Math.max(0, Math.min(1, (px * dx + py * dy) / lengthSquared));
                return Math.hypot(px - dx * t, py - dy * t) * 111.32 <= 0.015;
            }))
                hits++;
        }
        return hits / 40;
    };
    return covered(a, b) >= 0.90 && covered(b, a) >= 0.90;
}
