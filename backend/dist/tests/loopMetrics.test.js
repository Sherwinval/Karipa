import { describe, expect, it } from 'vitest';
import { analyzeLoop, isTrueLoop } from '../services/loopMetrics.js';
// Calamba-ish latitude. 0.009 deg of latitude is about 1 km.
const LAT0 = 14.2;
const LON0 = 121.15;
const DLAT_1KM = 0.009;
const DLON_1KM = 0.009 / Math.cos((LAT0 * Math.PI) / 180);
function square(sideKm) {
    const a = sideKm * DLAT_1KM;
    const b = sideKm * DLON_1KM;
    return [
        [LON0, LAT0],
        [LON0 + b, LAT0],
        [LON0 + b, LAT0 + a],
        [LON0, LAT0 + a],
        [LON0, LAT0],
    ];
}
function outAndBack(oneWayKm) {
    const east = LON0 + oneWayKm * DLON_1KM;
    return [[LON0, LAT0], [east, LAT0], [LON0, LAT0]];
}
/** A short shared street from the start, then a square loop, then back down the street. */
function lollipop(stemKm, loopSideKm) {
    const stemLat = LAT0 + stemKm * DLAT_1KM;
    const a = loopSideKm * DLAT_1KM;
    const b = loopSideKm * DLON_1KM;
    return [
        [LON0, LAT0],
        [LON0, stemLat],
        [LON0 + b, stemLat],
        [LON0 + b, stemLat + a],
        [LON0, stemLat + a],
        [LON0, stemLat],
        [LON0, LAT0],
    ];
}
describe('loop metrics', () => {
    it('accepts a closed square loop of about 4 km', () => {
        const metrics = analyzeLoop(square(1));
        expect(metrics.lengthMeters).toBeGreaterThan(3900);
        expect(metrics.lengthMeters).toBeLessThan(4100);
        expect(metrics.closureMeters).toBeLessThan(1);
        expect(metrics.retraceRatio).toBeLessThan(0.03);
        expect(isTrueLoop(metrics)).toBe(true);
    });
    it('rejects an out-and-back route even though it starts and ends at the same point', () => {
        const metrics = analyzeLoop(outAndBack(2.5));
        expect(metrics.closureMeters).toBeLessThan(1);
        expect(metrics.retraceRatio).toBeGreaterThan(0.9);
        expect(isTrueLoop(metrics)).toBe(false);
    });
    it('tolerates a short shared start street', () => {
        const metrics = analyzeLoop(lollipop(0.2, 1));
        expect(metrics.retraceRatio).toBeGreaterThan(0.05);
        expect(metrics.retraceRatio).toBeLessThan(0.15);
        expect(isTrueLoop(metrics)).toBe(true);
    });
    it('rejects a long stem with a small loop on the end', () => {
        const metrics = analyzeLoop(lollipop(1.5, 0.5));
        expect(metrics.retraceRatio).toBeGreaterThan(0.15);
        expect(isTrueLoop(metrics)).toBe(false);
    });
    it('rejects a route that does not come back to the start', () => {
        const route = square(1).slice(0, 3);
        const metrics = analyzeLoop(route);
        expect(metrics.closureMeters).toBeGreaterThan(1000);
        expect(metrics.retraceRatio).toBeLessThan(0.05);
        expect(isTrueLoop(metrics)).toBe(false);
    });
    it('handles sparse and degenerate input without throwing', () => {
        expect(isTrueLoop(analyzeLoop([]))).toBe(false);
        expect(isTrueLoop(analyzeLoop([[LON0, LAT0]]))).toBe(false);
        expect(isTrueLoop(analyzeLoop([[LON0, LAT0], [LON0, LAT0]]))).toBe(false);
    });
});
