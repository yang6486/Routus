import Foundation

/// 지도에서 실제 추천 조건을 전달하는 경로를 검증한다.
extension Checks {
  /// 위치 확인 및 지역 전환에 시간이 걸려도 범위와 마감은 유지한다.
  ///
  /// - Throws: 지도 검색 서비스에 전달한 요청이 다르면 실패한다.
  static func checkActivitySubmission() async throws {
    /// 기준점 확인보다 앞선 최초 제출 시각이다.
    let now = Date()
    /// 실제 입력 화면의 분 단위 계약으로 조건을 제출한다.
    var editor = QuickSearchConditionsViewModel(supportsMinutePreferences: true)
    editor.apply("45", isTime: true)
    editor.apply("8000", isTime: false)
    editor.toggleActivity(.rest)
    editor.setIndoorPreference(true)
    guard let criteria = editor.submit(), let input = ActivitySearchInput.submitted(
      criteria: criteria,
      includedIDs: ["b", "a", "a"],
      at: now
    ) else { throw Failure(description: "분 단위 조건 제출 실패") }
    /// 빈 저장 목록은 전체 검색으로 바뀌지 않는다.
    let empty = ActivitySearchInput.submitted(criteria: criteria, includedIDs: [])
    try check(empty == nil, "빈 저장 범위로 요청 생성")
    /// 지도에서 발송한 요청을 순서대로 기록한다.
    let service = Search()
    /// 실제 네트워크와 위치 센서를 사용하지 않는 지도 모델이다.
    let map = MainMapViewModel(
      placeSearchService: service,
      walkingRouteService: Routes(),
      tracker: Tracker()
    )
    map.submitActivitySearch(input, center: self.start, at: now.addingTimeInterval(10))
    try await self.wait("최초 검색 누락") { service.count == 1 }
    guard let next = map.currentActivitySearch else { throw Failure(description: "조건 유실") }
    map.resetPlaceSearch()
    /// 새 지역을 선택했다가 다시 현재 위치로 돌아온다.
    let region = SearchRegion(id: "end", name: "강남", center: self.end, subtitle: nil)
    map.selectRegion(region, resuming: next)
    try await self.wait("지역 변경 조회 누락") { service.count == 2 }
    map.returnToUserLocation(at: self.start)
    try await self.wait("내 위치 복귀 누락") { service.count == 3 }
    /// 도착한 순서대로 각 요청의 검색 중심을 확인한다.
    let centers = service.requests.map(\.center)
    try check(centers == [self.start, self.end, self.start], "기준점 불일치")
    for request in service.requests {
      guard case let .conditions(_, nil, filters, value?) = request else {
        throw Failure(description: "추천 요청 형식 오류")
      }
      try check(value.availableMinutes == 45 && value.availableTime == nil, "시간 구간 사용")
      try check(value.deadline == now.addingTimeInterval(2700), "마감 연장")
      try check(value.includedPlaceIDs == ["a", "b"], "저장 범위 변경")
      try check(value.preferIndoor == true && value.activityTypes == ["rest"], "조건 유실")
      try check(filters.maxBudgetKRWPerPerson == 8000, "예산 유실")
      try check(filters.maxDistanceMeters == 500, "기본 반경 유실")
    }
    map.submitSearch(.nearby(center: self.start))
    try check(map.currentActivitySearch == nil, "주변 검색에 이전 추천이 남음")
  }

  /// 실패 재시도는 동의를 다시 읽고 마감 이후에는 입력으로 돌려보낸다.
  ///
  /// - Throws: 기한이 연장되거나 이전 취향을 재전송하면 실패한다.
  static func checkActivityRetry() async throws {
    /// 매번 도보 조회 실패를 돌려주는 공통 사례다.
    let map = MainMapViewModel(
      placeSearchService: try SamplePlaceSearchService(caseID: "walkingError"),
      walkingRouteService: Routes(),
      tracker: Tracker()
    )
    /// 전체 장소를 대상으로 하는 기본 검색의 최초 시각이다.
    let now = Date()
    guard let input = ActivitySearchInput.submitted(
      criteria: RecommendationCriteria(),
      includedIDs: nil,
      at: now
    ) else { throw Failure(description: "기본 검색 누락") }
    map.preferredTypes = { _ in ["walk"] }
    map.submitActivitySearch(input, center: self.start, at: now)
    try await self.wait("도보 오류 누락") {
      map.statusBanner == .walkingRouteUnavailable(hasPreviousResults: false)
    }
    guard case let .conditions(_, _, _, first?) = map.lastRequest else {
      throw Failure(description: "조건 누락")
    }
    try check(first.includedPlaceIDs == nil && first.preferredActivityTypes == ["walk"], "취향")
    map.preferredTypes = { _ in nil }
    map.retrySearch(at: now.addingTimeInterval(30))
    guard case let .conditions(_, _, _, retry?) = map.lastRequest else {
      throw Failure(description: "재시도 누락")
    }
    try check(first.deadline == retry.deadline && retry.preferredActivityTypes == nil, "동의 철회")
    try await self.wait("재시도 미완료") {
      map.statusBanner == .walkingRouteUnavailable(hasPreviousResults: false)
    }
    /// 만료 시 조건 입력으로 돌아가는지 확인한다.
    var expired = false
    map.onActivitySearchExpired = { _ in expired = true }
    map.retrySearch(at: input.deadline)
    try check(expired, "마감 이후 재시도 허용")
  }
}

/// 공통 샘플 응답으로 앱이 상세 화면에 전달하는 정보를 확인한다.
extension Checks {
  /// 목록의 순위와 비교 후보, 실제 이동 시간과 예산을 그대로 사용한다.
  ///
  /// - Throws: 정상 추천에서 상세 일정이나 후보가 누락되면 실패한다.
  static func checkActivityDetail() async throws {
    /// 추천 결과 열 곳을 담은 공통 응답이다.
    let service = try SamplePlaceSearchService(caseID: "ten")
    /// 수동 선택한 지역에서 출발할 지도다.
    let map = MainMapViewModel(
      placeSearchService: service,
      walkingRouteService: Routes(),
      tracker: Tracker()
    )
    /// 기존 상세에서 가격을 비교할 때 사용할 입력 조건이다.
    var criteria = RecommendationCriteria()
    criteria.time = .init(minutes: 60)
    criteria.budget = .init(maximum: 10000)
    guard let now = service.clock, let input = ActivitySearchInput.submitted(
      criteria: criteria,
      includedIDs: nil,
      at: now
    ) else { throw Failure(description: "공통 검색 시각 누락") }
    map.selectRegion(SearchRegion(id: "end", name: "강남", center: self.end))
    map.submitActivitySearch(input, center: self.end, at: now)
    try await self.wait("정상 추천 누락") { map.isResultsSheetVisible }
    map.prepareForDetailEntry()
    guard let place = map.places.first, let context = map.recommendationContext(for: place),
      let schedule = context.schedule(place, now) else {
      throw Failure(description: "추천 상세 일정 누락")
    }
    try check(context.candidates.count == 10 && context.budget == 10000, "비교 후보와 예산")
    try self.checkRecommendationPage(
      places: context.candidates,
      now: now,
      deadline: input.deadline
    )
    try check(context.candidates.map { $0.recommendation?.rank } == Array(1...10), "순위 변경")
    try check(context.hoursVerified && schedule.isEstimated, "선택 지역과 영업 확인")
    try check(schedule.origin == self.end && schedule.deadline == input.deadline, "출발지와 마감")
    try check(schedule.walkingSeconds == 300 && schedule.activitySeconds == 1200, "시간 유실")
    try check(schedule.endAt == now.addingTimeInterval(1500), "종료 시각")
    /// 실제 저장 정보에 접근하지 않는 비교 검사용 임시 폴더다.
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    /// 기존 추천 상세의 가격 비교 로직을 그대로 사용한다.
    let detail = RecommendationDetailViewModel(
      place: place,
      store: try CoreDataFavoritesStore(storeURL: directory.appendingPathComponent("test.sqlite")),
      context: context
    )
    guard let other = detail.alternative(at: now) else {
      throw Failure(description: "절약 대안 누락")
    }
    try check(other.savings == 4500 && other.place == context.candidates[1], "최저가 동점 순서")
    try check(map.recommendationContext(for: other.place)?.budget == 10000, "대안 연결 누락")
    try check(detail.alternative(at: input.deadline) == nil, "만료된 대안 표시")
    map.restoreAfterDetail()
    map.submitSearch(.nearby(center: self.end))
    try check(map.recommendationContext(for: place) == nil, "주변 검색에 이전 일정 노출")
  }

  /// 공통 응답의 공개 범위와 숨김 및 마감 경계에서의 순서를 검사한다.
  ///
  /// - Parameters:
  ///   - places: 한 시간 조건을 통과한 공통 예시 열 곳이다.
  ///   - now: 공통 예시의 검색 시각이다.
  ///   - deadline: 최초 제출 시 정한 마감 시각이다.
  /// - Throws: 공개 범위나 비교 후보, 제외 사유가 달라지면 실패한다.
  private static func checkRecommendationPage(places: [Place], now: Date, deadline: Date) throws {
    for count in [0, 1, 3, 4, 10] {
      /// 응답 개수별 더보기 동작을 검증할 추천 목록이다.
      var page = RecommendationResultsPage(
        places: Array(places.prefix(count)),
        deadline: deadline,
        departureAt: now
      )
      try check(page.visiblePlaces == Array(places.prefix(min(count, 3))), "최초 공개 범위")
      try check(page.canExpand == (count > 3), "더보기 표시 조건")
      try check(page.remainingCount == max(0, count - 3), "더보기 개수")
      page.expand()
      page.expand()
      try check(page.visiblePlaces == Array(places.prefix(count)), "펼침 후 순서 변경")
      try check(!page.canExpand && page.remainingCount == 0, "더보기 중복")
    }

    /// 첫 후보의 종료 시각이 마감과 정확히 일치하는 출발 시각이다.
    let boundary = deadline.addingTimeInterval(-1500)
    /// 숨김과 만료를 별도로 전달하는지 확인할 추천 묶음이다.
    var page = RecommendationResultsPage(places: places, deadline: deadline, departureAt: now)
    try check(page.eligiblePlaces == places, "펼치기 전 비교 후보 누락")
    page.hide(placeID: places[1].id)
    try check(page.visiblePlaceIDs == [places[0].id, places[2].id, places[3].id], "숨김 후 순서")
    try check(page.hiddenPlaceIDs == [places[1].id] && page.remainingCount == 6, "숨김 누락")
    page.expand()
    page.removeExpiredPlaces(departureAt: boundary, deadline: deadline)
    try check(page.visiblePlaces.first == places[0], "마감과 일치하는 후보 제외")
    page.removeExpiredPlaces(departureAt: boundary.addingTimeInterval(1), deadline: deadline)
    try check(page.expiredPlaceIDs.contains(places[0].id), "마감 1초 초과 후보 유지")
    try check(page.expiredPlaceIDs.isDisjoint(with: page.hiddenPlaceIDs), "숨김과 만료 혼동")
    page.removeExpiredPlaces(departureAt: deadline, deadline: deadline)
    try check(page.visiblePlaces.isEmpty && !page.canExpand, "전체 만료 후 후보 잔존")
  }

  /// 이유가 없는 조건 기준 추천도 마감 경계까지 상세 일정을 제공한다.
  ///
  /// - Throws: 대체 활동이 일반 장소로 처리되거나 만료된 일정이 남으면 실패한다.
  static func checkFallbackDetail() async throws {
    /// 도보 일부 미확인과 추천 대체가 동시에 발생한 공통 응답이다.
    let service = try SamplePlaceSearchService(caseID: "partialFallback")
    /// 현재 위치에서 추천을 요청하는 지도다.
    let map = MainMapViewModel(
      placeSearchService: service,
      walkingRouteService: Routes(),
      tracker: Tracker()
    )
    guard let now = service.clock, let input = ActivitySearchInput.submitted(
      criteria: RecommendationCriteria(),
      includedIDs: nil,
      at: now
    ) else { throw Failure(description: "기본 추천 누락") }
    map.submitActivitySearch(input, center: self.start, at: now)
    try await self.wait("대체 추천 누락") { map.isResultsSheetVisible }
    guard let place = map.places.first, let context = map.recommendationContext(for: place) else {
      throw Failure(description: "조건 기준 추천 상세 누락")
    }
    try check(map.resultsTitle == "조건 기준 추천" && map.showsRecommendationPages, "대체 구분")
    try check(place.recommendation?.reason == nil, "없는 추천 이유를 생성")
    try check(context.schedule(place, now)?.isEstimated == false, "현재 위치 기준 누락")
    try check(context.schedule(place, now.addingTimeInterval(300)) != nil, "정시 도착 제외")
    try check(context.schedule(place, now.addingTimeInterval(301)) == nil, "마감 후 일정 허용")
  }
}
