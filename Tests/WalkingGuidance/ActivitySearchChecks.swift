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
    page.recordExposure(alternativeID: places[5].id)
    try check(page.seenPlaceIDs == Set(page.visiblePlaceIDs + [places[5].id]), "미공개 후보 제외 오류")
    /// 아직 공개하지 않은 후보까지 포함한 최초 만료 경계다.
    let limit = page.nextDepartureLimit(deadline: deadline)
    /// 경계 시각과 직후를 비교하기 위한 별도 묶음이다.
    var timed = page
    timed.removeExpiredPlaces(departureAt: limit, deadline: deadline)
    try check(timed.expiredPlaceIDs.isEmpty, "출발 가능 경계에서 후보 만료")
    timed.removeExpiredPlaces(departureAt: limit.addingTimeInterval(1), deadline: deadline)
    try check(!timed.expiredPlaceIDs.isEmpty, "첫 만료 시점 누락")
    page.hide(placeID: places[1].id)
    page.recordExposure()
    /// 이전 요청과 중복되는 ID와 직접 연 대안도 한 번씩만 제외한다.
    let excluded = page.exclusions(addingTo: ["prior", places[0].id])
    try check(excluded == (places.prefix(4).map(\.id) + [places[5].id, "prior"]).sorted(), "제외 누락")
    try checkResultNotices(page: page)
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

  /// 유효 후보와 응답 종류별로 후속 동작과 제자리 안내를 확인한다.
  ///
  /// - Parameter page: 일부만 공개한 추천 묶음이다.
  /// - Throws: 마감이나 도보 검증 결과와 맞지 않는 안내가 있으면 실패한다.
  private static func checkResultNotices(page: RecommendationResultsPage) throws {
    /// 저장 범위에서 제외 목록을 적용한 요청의 안내를 만든다.
    ///
    /// - Parameters:
    ///   - outcome: 서버의 응답 상태다.
    ///   - seconds: 마감까지 남은 초다.
    ///   - results: 표시할 후보 묶음이다.
    /// - Returns: 결과 시트의 안내와 가능한 동작이다.
    func notice(
      _ outcome: RecommendationResultNotice.Outcome,
      _ seconds: TimeInterval,
      _ results: RecommendationResultsPage = RecommendationResultsPage()
    ) -> RecommendationResultNotice {
      RecommendationResultNotice(
        outcome: outcome,
        page: results,
        remaining: seconds,
        hasExclusions: true,
        savedOnly: true
      )
    }

    /// 도보 검증을 마친 정상 응답이다.
    let success = RecommendationResultNotice.Outcome.success(incomplete: false, fallback: false)
    /// 마감까지 정확히 7분 남은 빈 결과다.
    let empty = notice(success, 420)
    try check(empty.canRevisit && empty.canSearchAll, "제외 초기화와 범위 변경")
    try check(empty.message?.contains("제자리") == true, "7분 안내 누락")
    try check(notice(success, 419).message?.contains("제자리") == false, "7분 미만 안내")
    /// 일부 도보 미확인과 대체 추천이 겹친 응답이다.
    let partial = RecommendationResultNotice.Outcome.success(incomplete: true, fallback: true)
    /// 검증된 후보가 있으면 두 안내를 함께 보여준다.
    let combined = notice(partial, 900, page)
    try check(combined.message?.split(separator: "\n").count == 2, "부분 성공 안내")
    try check(!combined.canRequestNew && !combined.canRetry, "펼치기 전 요청")
    /// 마지막 후보를 숨긴 뒤에도 마감 전에는 새 묶음을 요청할 수 있다.
    var hidden = page
    hidden.expand()
    for outcome in [success, partial] {
      /// 모든 후보를 펼친 목록 맨 아래에 새 추천만 제공한다.
      let expanded = notice(outcome, 900, hidden)
      try check(expanded.canRequestNew && !expanded.canRetry, "목록 끝 새 추천")
    }
    for id in hidden.visiblePlaceIDs {
      hidden.hide(placeID: id)
    }
    for outcome in [success, partial] {
      /// 직접 숨긴 경우는 최초 조회 실패와 구분한다.
      let exhausted = notice(outcome, 900, hidden)
      try check(exhausted.message == "남은 추천이 없어요.", "전체 숨김 안내")
      try check(exhausted.canRequestNew && !exhausted.canRetry, "전체 숨김 후 새 추천")
      try check(!exhausted.canRevisit && !exhausted.canSearchAll, "전체 숨김 후 추가 버튼")
    }
    try check(!notice(success, 0, hidden).canRequestNew, "마감 후 새 묶음 요청")
    for outcome in [partial, .networkFailure, .walkingFailure, .dataFailure] {
      /// 검증을 마치지 못한 빈 결과다.
      let failed = notice(outcome, 900)
      try check(!failed.canRequestNew, "최초 실패 후 새 추천")
      try check(!notice(outcome, 900, page).canRetry, "기존 후보가 있을 때 재시도")
      try check(failed.canRetry && failed.message?.contains("제자리") == false, "실패 안내")
    }
    try check(!notice(.invalid, 900).canRetry, "잘못된 조건 재시도")
    /// 마감 후에는 다른 동작보다 시간 재설정을 우선한다.
    let ended = notice(.networkFailure, 0)
    try check(ended.requiresNewTime && !ended.canRetry && !ended.canRevisit, "마감 후 요청")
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
