export interface ActivitySummary {
  activityType: string;
  distanceKm: number;
  durationSeconds: number;
  averagePaceMinPerKm: number | null;
  averageSpeedKmh: number | null;
  calories: number | null;
  date: string;
}

export interface RouteRecommendationRequest {
  activityType: 'walking' | 'jogging' | 'running' | 'cycling';
  targetDistanceKm?: number;
  routePreferences?: {
    avoidHills?: boolean;
    preferScenic?: boolean;
    preferShade?: boolean;
    preferLoop?: boolean;
    preferredTerrain?: string;
  };
  startLocation?: { lat: number; lng: number };
  additionalNotes?: string;
}

export interface RouteCandidateForRanking {
  viaPopularCorridor?: boolean;
  corridorCoveragePercent?: number;
  provider?: 'ors' | 'valhalla';
  targetDistanceKm?: number;
  distanceDeviationKm?: number;
  /** Legacy caller compatibility; never sent to the comparator. */
  baselineScore?: number;
  durationSeconds?: number;
  retraceRatio?: number;
  preferenceMetadata?: import('./routingService.js').CandidateRoute['preferenceMetadata'];
  calibrated?: boolean;
  distanceMethod?: 'provider' | 'trimmed_geometry';
  backtrackingRatio?: number;
  generationNote?: string;
  id: string;
  distanceKm: number;
  absoluteDeviationKm: number;
  isLoop: boolean;
  majorRoadRatio?: number;
  sidewalkRatio?: number;
  cyclingLaneRatio?: number;
}

export interface RoutePreferenceInterpretation {
  constraints: {
    avoidMajorRoads: boolean | null;
    preferSidewalks: boolean | null;
    preferLoop: boolean | null;
    preferCyclingInfrastructure: boolean | null;
    avoidHills: boolean | null;
  };
  unsupportedPreferences: string[];
}

export interface RouteCandidateEvaluation {
  overallInsight?: string;
  routeReasons?: { routeId: string; reason: string }[];
  rankedIds?: string[];
  comparisonInsight?: string;
  rankedRouteIds: string[];
  candidateReasons: { routeId: string; reason: string }[];
  distanceInsight: string;
}

export interface RouteCandidateAdjustment {
  additionalScales: number[];
  explanation: string;
  suggestions: string[];
}

export interface RouteRecommendationResult {
  summary: string;
  reasoning: string;
  routePreferences: {
    suggestedDistanceKm: number;
    activityType: string;
    preferredTerrain: string;
    suggestedPaceMinPerKm: number | null;
    avoidHills: boolean;
    preferScenic: boolean;
    preferShade: boolean;
    preferLoop: boolean;
  };
  fitnessInsight: string;
  warnings: string[];
  tips: string[];
}

export interface FitnessInsightsResult {
  summary: string;
  weeklyStats: {
    totalDistanceKm: number;
    totalActivities: number;
    averagePaceMinPerKm: number | null;
    totalCalories: number | null;
  };
  trends: string;
  strengths: string[];
  areasToImprove: string[];
  nextGoalSuggestion: string;
  warnings: string[];
}

export interface UnavailableDistanceExplanation {
  explanation: string;
  suggestions: string[];
}

export interface RoutePreferencesForEvaluation {
  notes?: string;
  userPreferences?: import('./routingService.js').RoutePreferences;
  parsedPreferences?: RoutePreferenceInterpretation['constraints'];
  additionalNotes?: string;
  avoidMajorRoads?: boolean;
  preferSidewalks?: boolean;
  preferLoop?: boolean;
  preferCyclingInfrastructure?: boolean;
  avoidHills?: boolean;
}
