#!/bin/bash
set -euo pipefail
tests="$(cd "$(dirname "$0")" && pwd)"
cd "$tests/../../Routus/Routus"
build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT
for name in recommendation-cases.json recommendation-detail-cases.json; do
  sample="Features/RecommendationsFavorites/Resources/$name"
  cmp "../../docs/specs/$name" "$sample"
  cp "$sample" "$build/"
done

xcrun swiftc -D DEBUG -default-isolation MainActor -module-cache-path "$build/cache" \
  Shared/Extensions/GeoMath.swift Features/MainMap/Map/MapRoutePath.swift \
  Shared/PlaceSearchModels.swift Shared/Models/PlaceModels.swift \
  Shared/Services/ServiceProtocols.swift Services/URLSessionPlaceSearchService.swift \
  Services/URLSessionRecommendationDetailService.swift \
  Services/RecommendationDetailCache.swift \
  Services/Location/WalkingLocationTracker.swift \
  Services/Kakao/{KakaoWalkingRouteService,KakaoDrivingRouteService}.swift \
  Services/Kakao/KakaoTransitRouteService.swift \
  Features/MainMap/WalkingRoutePreview.swift Shared/Extensions/PlaceFormatters.swift \
  Features/WalkingDirections/RouteDirection+Presentation.swift \
  Features/WalkingDirections/TransitDetails+Presentation.swift \
  Features/PlaceDetail/{PlacesDetail,PlaceDetailViewModel}.swift \
  Shared/Models/RecommendationDetail.swift \
  Shared/Models/ActivityTiming.swift \
  Features/RecommendationsFavorites/Recommendations/RecommendationDetailViewModel.swift \
  Features/RecommendationsFavorites/Activity/*.swift \
  Features/RecommendationsFavorites/Recommendations/RecommendationResultsPage.swift \
  Features/RecommendationsFavorites/Recommendations/QuickSearchConditionsViewModel.swift \
  Features/RecommendationsFavorites/Resources/PlaceCategoryGroup.swift \
  Features/RecommendationsFavorites/Data/SampleRecommendationDetailService.swift \
  Features/RecommendationsFavorites/Data/{SamplePlaceSearchService,FavoritesEditingStore,CoreDataFavoritesStore}.swift \
  Features/MainMap/{MainMapState,MainMapViewModel,WalkingRouteProgress}.swift \
  Features/MainMap/Debug/{WalkingDebugRecorder,WalkingSimulation}.swift \
  Features/MainMap/{WalkingInstructions,WalkingViewport}.swift \
  "$tests"/Field/Replay.swift "$tests"/Simulation/ReplayRoute.swift \
  "$tests"/*.swift -o "$build/checks"
"$build/checks"
