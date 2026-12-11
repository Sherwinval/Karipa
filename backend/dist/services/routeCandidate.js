export function normalizeCandidate(route, target) {
    if (route.provider !== 'ors' && route.provider !== 'valhalla')
        throw new Error('Unsupported routing engine');
    return { ...route, provider: route.provider, targetDistanceKm: target,
        distanceDeviationKm: Math.abs(route.distanceKm - target), isLoop: route.features.isLoop,
        coordinates: route.geometry,
        preferenceMetadata: { dynamicCosting: false, isLoop: route.features.isLoop, backtrackingRatio: route.features.backtrackingRatio ?? 0,
            ...route.preferenceMetadata },
    };
}
