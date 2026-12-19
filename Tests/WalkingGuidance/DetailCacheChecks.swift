import Foundation

/// 검색 교체, 시간 변화, 취소보다 늦게 도착하는 응답을 재현한다.
@MainActor
private final class DetailProbe: RecommendationDetailService {
  /// 검색 시각과 기기 시계를 분리한다.
  let start = Date(timeIntervalSince1970: 1_800_000_000)
  /// 최초 검색 후 경과한 초다.
  var elapsed: TimeInterval = 0
  /// 서비스에 실제 전달된 요청들이다.
  var requests: [RecommendationDetailRequest] = []
  /// 다음 요청을 의도적으로 실패시킬지 나타낸다.
  var fail = false
  /// 현장 시간 합계 검증에 사용할 단계 시간(분)이다.
  var minutes = 20
  /// 다음 응답을 수동으로 재개할지 나타낸다.
  var hold = false
  /// 호출 취소와 관계없이 테스트가 재개할 때까지 대기한다.
  var pause: CheckedContinuation<Void, Never>?
  /// 검색 시각을 직접 조절할 수 있는 캐시다.
  lazy var cache = RecommendationDetailCache(service: self) { [unowned self] in
    self.start.addingTimeInterval(self.elapsed)
  }

  /// 장소 B는 1분, 나머지는 10분 이후 입장할 수 없다.
  ///
  /// - Parameter id: 장소 ID다.
  /// - Returns: 도보 1분과 현장 20분이 필요한 추천 장소다.
  func place(_ id: String) -> Place {
    Place(
      id: id,
      name: id,
      category: "카페",
      coordinate: Coordinate(latitude: 37, longitude: 127),
      distanceMeters: 50,
      details: nil,
      recommendation: Recommendation(
        activityID: id + "-rest",
        activityName: "휴식",
        walkingDurationSeconds: 60,
        estimatedDurationSeconds: 1200,
        estimatedCostKRWPerPerson: 0,
        latestArrivalAt: self.start.addingTimeInterval(id == "B" ? 120 : 660)
      )
    )
  }

  /// 동일한 후보가 다른 검색에서도 돌아오는 경우를 준비한다.
  ///
  /// - Parameter name: 서버가 발급한 요약을 구분하는 문자열이다.
  func begin(_ name: String = "first") {
    self.cache.replaceSearch(
      PlaceSearchResponse(
        places: ["A", "B", "C", "D"].map(self.place),
        recommendationUnavailable: true,
        detailContext: .init(summary: name, signature: "test")
      ),
      deadline: self.start.addingTimeInterval(1860),
      allowPersonalization: true
    )
  }

  /// 실제 요청을 기록하고 서버의 응답 지연과 오류를 재현한다.
  ///
  /// - Parameter request: 캐시를 통과한 요청이다.
  /// - Returns: 선택한 활동과 두 비교가 담긴 설명이다.
  /// - Throws: 실패로 지정한 전송은 일시 오류를 반환한다.
  func detail(_ request: RecommendationDetailRequest) async throws -> RecommendationDetail {
    self.requests.append(request)
    if self.fail { throw RecommendationDetailError.unavailable }
    if self.hold {
      self.hold = false
      await withCheckedContinuation { self.pause = $0 }
    }
    return RecommendationDetail(
      placeID: request.placeID,
      activityID: request.activityID,
      reason: request.detailContext.summary,
      steps: [.init(minutes: self.minutes, text: "쉬어 보세요.")],
      personalization: request.allowPersonalization == true ? "선호한 활동" : nil,
      comparisons: ["B", "D"].filter { $0 != request.placeID }.map {
        .init(placeID: $0, activityID: $0 + "-rest", advantage: "가까워요", tradeoff: "비싸요")
      },
      keywords: ["휴식"]
    )
  }

  /// 전송이 시작되면 보류 중인 작업을 반환한다.
  ///
  /// - Returns: 취소 또는 검색 교체를 기다리는 상세 요청이다.
  /// - Throws: 전송이 시작되지 않으면 검사 실패를 알린다.
  func startPaused() async throws -> Task<RecommendationDetail, Error> {
    self.hold = true
    /// 완료 시점을 검사에서 직접 제어하는 첫 호출이다.
    let task = Task { try await self.cache.detail(for: self.place("A")) }
    /// 테스트가 무한 대기하지 않도록 제한한다.
    let limit = ContinuousClock.now.advanced(by: .seconds(3))
    while self.pause == nil {
      guard ContinuousClock.now < limit else {
        task.cancel()
        throw Failure(description: "상세 요청 대기 초과")
      }
      await Task.yield()
    }
    return task
  }

  /// 보류한 전송을 취소 여부와 무관하게 재개한다.
  func release() {
    self.pause?.resume()
    self.pause = nil
  }
}

/// 검색 결과의 수명과 상세 요청 공유를 검증한다.
extension Checks {
  /// 같은 검색에서만 A → B → A가 두 번의 전송으로 끝나야 한다.
  ///
  /// - Throws: 검색 간 재사용 또는 중복 전송 시 발생한다.
  static func checkDetailReuse() async throws {
    /// 조건 기준 대체 추천도 같은 캐시를 사용한다.
    let probe = DetailProbe()
    probe.begin()
    for id in ["A", "B", "A"] {
      _ = try await probe.cache.detail(for: probe.place(id))
    }
    try check(probe.requests.map(\.placeID) == ["A", "B"], "검색 내 재사용 실패")
    probe.begin("next")
    /// 같은 장소의 새로운 검색 설명이다.
    let next = try await probe.cache.detail(for: probe.place("A"))
    try check(next.reason == "next" && probe.requests.count == 3, "새 검색에 이전 설명 사용")
    probe.cache.replaceSearch(.init(places: [probe.place("A")]), deadline: probe.start)
    do {
      _ = try await probe.cache.detail(for: probe.place("A"))
      throw Failure(description: "요약 없는 검색 허용")
    } catch RecommendationDetailError.invalidRequest {}
    try check(probe.requests.count == 3, "요약 없는 검색 전송")
  }

  /// 실패와 잘못된 시간 합계가 재시도를 막지 않는지 확인한다.
  ///
  /// - Throws: 실패한 응답이 저장되거나 재시도에 실패하면 발생한다.
  static func checkDetailRetry() async throws {
    /// 일시 오류와 잘못된 응답 뒤에 정상 응답을 보낸다.
    let probe = DetailProbe()
    probe.begin()
    probe.fail = true
    do {
      _ = try await probe.cache.detail(for: probe.place("A"))
      throw Failure(description: "일시 오류 무시")
    } catch RecommendationDetailError.unavailable {}
    probe.fail = false
    probe.minutes = Int.max
    do {
      _ = try await probe.cache.detail(for: probe.place("A"))
      throw Failure(description: "시간 합계 검증 누락")
    } catch RecommendationDetailError.invalidResponse {}
    probe.minutes = 20
    _ = try await probe.cache.detail(for: probe.place("A"))
    try check(probe.requests.count == 3, "실패 후 재시도 누락")
  }

  /// 숨긴 장소와 시각 경계를 넘은 비교만 제거하고 동의 철회 시 설명을 폐기한다.
  ///
  /// - Throws: 유효하지 않은 설명이나 비교가 남으면 발생한다.
  static func checkDetailVisibility() async throws {
    /// B와 D를 비교하는 A의 상세 설명을 보관한다.
    let probe = DetailProbe()
    probe.begin()
    /// 복귀할 때마다 같은 장소를 조회한다.
    let a = probe.place("A")
    _ = try await probe.cache.detail(for: a)
    probe.elapsed = 60
    try check(probe.cache.cachedDetail(for: a)?.comparisons.count == 2, "경계 시각 오류")
    probe.elapsed = 61
    /// 입장 가능한 4위 후보만 남는다.
    let valid = try await probe.cache.detail(for: a)
    try check(valid.comparisons.map(\.placeID) == ["D"], "만료된 비교 노출")
    probe.cache.update(hiddenPlaceIDs: ["D"], allowPersonalization: true)
    try check(probe.cache.cachedDetail(for: a)?.comparisons == [], "숨긴 비교 노출")
    try check(probe.requests.count == 1, "비교만 바뀌었는데 재전송")
    probe.cache.update(hiddenPlaceIDs: ["D"], allowPersonalization: false)
    try check(probe.cache.cachedDetail(for: a) == nil, "동의 철회 후 캐시 유지")
    /// 동의를 철회한 뒤 새로 받은 설명이다.
    let plain = try await probe.cache.detail(for: a)
    try check(plain.personalization == nil && probe.requests.count == 2, "개인화 재노출")
    try check(probe.requests.last?.hiddenPlaceIDs == ["D"], "숨김 미전송")
    probe.elapsed = 601
    try check(probe.cache.cachedDetail(for: a) == nil, "만료된 설명 유지")
    do {
      _ = try await probe.cache.detail(for: a)
      throw Failure(description: "만료 선택 허용")
    } catch RecommendationDetailError.expired {}
    try check(probe.requests.count == 2, "만료 후 재전송")
  }

  /// 동일한 활동의 중복 요청을 합치고 취소한 호출만 중단한다.
  ///
  /// - Throws: 중복 전송 또는 다른 호출의 취소가 발생하면 실패한다.
  static func checkDetailSharing() async throws {
    /// 먼저 시작한 전송은 두 번째 호출을 취소한 뒤 재개한다.
    let probe = DetailProbe()
    probe.begin()
    /// 최초 전송을 기다리는 호출이다.
    let first = try await probe.startPaused()
    defer { probe.release() }
    /// 추가 호출이 시작됐음을 알리는 신호다.
    let (started, signal) = AsyncStream<Void>.makeStream()
    /// 동일 활동의 두 번째 호출이다.
    let second = Task {
      signal.yield()
      return try await probe.cache.detail(for: probe.place("A"))
    }
    /// 두 번째 호출을 등록한 다음 취소한다.
    var iterator = started.makeAsyncIterator()
    _ = await iterator.next()
    second.cancel()
    do {
      _ = try await second.value
      throw Failure(description: "개별 취소 실패")
    } catch is CancellationError {}
    probe.release()
    _ = try await first.value
    try check(probe.requests.count == 1, "공유 전송 중복")
  }

  /// 한 전송이 완료되면 기다리는 두 호출 모두 같은 값을 받아야 한다.
  ///
  /// - Throws: 전송이 중복되거나 서로 다른 결과가 반환되면 발생한다.
  static func checkSharedDetailSuccess() async throws {
    /// 두 호출 모두 응답을 기다리는 상황을 재현한다.
    let probe = DetailProbe()
    probe.begin()
    /// 먼저 등록한 호출이다.
    let first = try await probe.startPaused()
    /// 현재 호출이 캐시에 등록된 뒤 메인 실행 흐름에서 보류를 해제한다.
    Task { @MainActor in probe.release() }
    /// 첫 호출과 같은 전송에 합류한다.
    let second = try await probe.cache.detail(for: probe.place("A"))
    try check(try await first.value == second && probe.requests.count == 1, "공유 결과 불일치")
  }

  /// 유일한 호출이 취소된 뒤 전송이 뒤늦게 성공해도 다음 요청은 다시 보낸다.
  ///
  /// - Throws: 취소한 호출의 결과를 재사용하면 발생한다.
  static func checkLastDetailCancellation() async throws {
    /// 전송 계층이 취소 후에도 성공 응답을 돌려주는 경우다.
    let probe = DetailProbe()
    probe.begin()
    /// 유일한 호출이므로 이 호출을 취소하면 전송도 취소된다.
    let task = try await probe.startPaused()
    task.cancel()
    do {
      _ = try await task.value
      throw Failure(description: "취소한 상세 요청이 성공함")
    } catch is CancellationError {}
    probe.release()
    await Task.yield()
    try check(probe.cache.cachedDetail(for: probe.place("A")) == nil, "취소된 값 저장")
    _ = try await probe.cache.detail(for: probe.place("A"))
    try check(probe.requests.count == 2, "취소 후 재전송 누락")
  }

  /// 새 검색과 동의 철회는 이미 진행 중인 응답까지 무효화한다.
  ///
  /// - Throws: 늦은 응답이 새 검색이나 철회한 동의에 영향을 주면 발생한다.
  static func checkLateDetail() async throws {
    for replaced in [true, false] {
      /// 이전 요청과 새 요청의 도착 순서를 바꾼다.
      let probe = DetailProbe()
      probe.begin()
      /// 교체 전에 시작한 요청이다.
      let old = try await probe.startPaused()
      defer { probe.release() }
      if replaced {
        probe.begin("replacement")
      } else {
        probe.cache.update(hiddenPlaceIDs: [], allowPersonalization: false)
      }
      /// 변경 직후 성공한 요청을 캐시에 저장한다.
      let latest = try await probe.cache.detail(for: probe.place("A"))
      probe.release()
      do {
        _ = try await old.value
        throw Failure(description: "이전 요청 결과 노출")
      } catch is CancellationError {}
      try check(probe.cache.cachedDetail(for: probe.place("A")) == latest, "늦은 응답 덮어씀")
      try check(probe.requests.count == 2, "무효화 후 재요청 누락")
    }
  }

  /// 전송 중 만료된 활동은 캐시에 남기지 않는다.
  ///
  /// - Throws: 만료된 상세가 반환되거나 저장되면 발생한다.
  static func checkDetailExpiryInFlight() async throws {
    /// 응답을 기다리던 중 마감 시각을 넘긴다.
    let probe = DetailProbe()
    probe.begin()
    /// 활동이 가능할 때 시작한 요청이다.
    let task = try await probe.startPaused()
    probe.elapsed = 601
    probe.release()
    do {
      _ = try await task.value
      throw Failure(description: "생성 중 만료 무시")
    } catch RecommendationDetailError.expired {}
    try check(probe.cache.cachedDetail(for: probe.place("A")) == nil, "만료 캐시")
  }
}
