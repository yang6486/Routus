import Foundation

/// 현재 검색의 전체 후보를 기준으로 설명과 진행 중인 요청을 공유한다.
///
/// 새 목록을 받으면 replaceSearch를 호출하고, 더보기나 단순 복귀 시에는 유지한다.
/// 숨김과 동의가 바뀌면 update를 호출하고 표시 직전에 cachedDetail로 다시 확인한다.
@MainActor
final class RecommendationDetailCache {
  /// 같은 장소라도 활동이 바뀌면 다른 설명으로 취급한다.
  private struct Key: Hashable {
    /// 검색 결과에 포함된 장소의 식별자다.
    let placeID: String
    /// 해당 장소에서 선택한 활동의 식별자다.
    let activityID: String
  }

  /// 검색을 교체하면 같은 장소의 이전 응답도 폐기한다.
  private struct Search {
    /// 검색과 동의 변경을 구분하는 메모리 전용 식별자다.
    let id = UUID()
    /// 서버가 발급한 요약과 서명 원문이다.
    let context: RecommendationDetailContext
    /// 더보기 전의 후보도 포함하는 목록이다.
    let places: [Place]
    /// 최초 검색 조건에서 확정한 마감 시각이다.
    let deadline: Date
    /// 이번 검색에 선호 정보를 사용할 수 있는지 나타낸다.
    let consent: Bool
  }

  /// 한 활동을 기다리는 호출별로 취소할 수 있는 공동 요청이다.
  private struct Pending {
    /// 이전 요청과 재시도 응답을 구분한다.
    let id: UUID
    /// 마지막 호출이 취소될 때 함께 중단할 전송이다.
    let task: Task<Void, Never>
    /// 전송 결과를 기다리는 호출별 이어가기 지점이다.
    var waiters: [UUID: CheckedContinuation<RecommendationDetail, Error>]
  }

  /// 실제 또는 모의 상세 서비스다.
  private let service: any RecommendationDetailService
  /// 표시와 응답 시점의 활동 유효성을 확인할 시계다.
  private let now: () -> Date
  /// 현재 한 검색만 보관하고 요약을 직접 해석하지 않는다.
  private var search: Search?
  /// 현재 목록에서 숨긴 장소다.
  private var hidden: Set<String> = []
  /// 검증을 통과한 성공 응답만 보관한다.
  private var saved: [Key: RecommendationDetail] = [:]
  /// 동일 활동에 대한 중복 전송을 막는다.
  private var pending: [Key: Pending] = [:]

  /// 상세 서비스와 현재 시각을 주입한다.
  ///
  /// - Parameters:
  ///   - service: 서명된 요청을 전송할 서비스다.
  ///   - now: 시간 경계 검사용 시계다.
  init(service: any RecommendationDetailService, now: @escaping () -> Date = { Date() }) {
    self.service = service
    self.now = now
  }

  /// 검색을 종료하고 모든 대기자와 이전 응답을 정리한다.
  func reset() {
    self.search = nil
    self.hidden.removeAll()
    self.saved.removeAll()
    for key in self.pending.keys { self.cancel(key) }
  }

  /// 새 검색 결과가 확정되면 이전 검색의 모든 상태를 폐기한다.
  ///
  /// - Parameters:
  ///   - response: 원본 요약과 전체 후보가 있는 검색 응답이다.
  ///   - deadline: 현재 검색의 마감 시각이다.
  ///   - allowPersonalization: 현재 선호 사용 동의 여부다.
  func replaceSearch(
    _ response: PlaceSearchResponse,
    deadline: Date,
    allowPersonalization: Bool = false
  ) {
    self.reset()
    guard let context = response.detailContext else { return }
    self.search = Search(
      context: context,
      places: response.places,
      deadline: deadline,
      consent: allowPersonalization
    )
  }

  /// 동의가 바뀌면 이전 설명과 전송을 폐기하고 숨긴 선택의 요청만 개별 취소한다.
  ///
  /// - Parameters:
  ///   - hiddenPlaceIDs: 이번 목록에서 숨긴 전체 장소 ID다.
  ///   - allowPersonalization: 사용자의 현재 선호 사용 동의 여부다.
  func update(hiddenPlaceIDs: Set<String>, allowPersonalization: Bool) {
    guard let search = self.search else { return }
    if search.consent != allowPersonalization {
      self.reset()
      self.search = Search(
        context: search.context,
        places: search.places,
        deadline: search.deadline,
        consent: allowPersonalization
      )
    }
    self.hidden = hiddenPlaceIDs.intersection(search.places.map(\.id))
    for key in self.pending.keys where self.hidden.contains(key.placeID) {
      self.cancel(key)
    }
  }

  /// 통신 없이 복귀 시점에도 유효한 설명만 반환한다.
  ///
  /// - Parameter place: 상세에 표시하는 검색 결과다.
  /// - Returns: 만료·숨김 비교를 제외한 설명이며 사용할 수 없으면 nil이다.
  func cachedDetail(for place: Place) -> RecommendationDetail? {
    guard let search = self.search, let id = place.recommendation?.activityID else { return nil }
    /// 현재 검색에 한정된 장소와 활동 조합이다.
    let key = Key(placeID: place.id, activityID: id)
    guard let detail = self.saved[key] else { return nil }
    return try? self.visible(detail, key: key, search: search)
  }

  /// 유효한 캐시를 재사용하고 같은 활동의 전송이 진행 중이면 결과를 함께 기다린다.
  ///
  /// - Parameter place: 전체 추천 결과에서 선택한 장소다.
  /// - Returns: 현재 검색과 시간, 동의에 맞는 설명이다.
  /// - Throws: 선택 오류와 만료, 전송 실패 또는 검색 교체와 취소를 전달한다.
  func detail(for place: Place) async throws -> RecommendationDetail {
    try Task.checkCancellation()
    guard let search = self.search, let id = place.recommendation?.activityID else {
      throw RecommendationDetailError.invalidRequest
    }
    /// 검색을 교체할 때 저장소 전체를 비우므로 검색 안에서만 유일한 키다.
    let key = Key(placeID: place.id, activityID: id)
    if let cached = self.saved[key] {
      return try self.visible(cached, key: key, search: search)
    }
    _ = try self.activity(key, search: search, at: self.now())
    /// 한 호출이 취소돼도 나머지 호출은 계속 기다린다.
    let waiter = UUID()
    /// 공유 전송이 완료된 후 각 호출이 다시 현재 검색을 확인한다.
    let detail = try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        self.enqueue(key, search: search, waiter: waiter, continuation: continuation)
      }
    } onCancel: {
      Task { @MainActor in self.cancel(key, waiter: waiter) }
    }
    try Task.checkCancellation()
    guard self.search?.id == search.id else { throw CancellationError() }
    return try self.visible(detail, key: key, search: search)
  }
}

// MARK: - 요청 공유

/// 모든 대기자와 전송 상태를 메인 실행 흐름에서 변경한다.
private extension RecommendationDetailCache {
  /// 각 호출을 등록하고 가장 먼저 등록한 호출에서만 전송한다.
  ///
  /// - Parameters:
  ///   - key: 현재 선택한 장소와 활동이다.
  ///   - search: 요청 시작 시점의 검색이다.
  ///   - waiter: 호출별 식별자다.
  ///   - continuation: 전송 완료 또는 취소 시 재개할 호출이다.
  private func enqueue(
    _ key: Key,
    search: Search,
    waiter: UUID,
    continuation: CheckedContinuation<RecommendationDetail, Error>
  ) {
    if self.pending[key] != nil {
      self.pending[key]?.waiters[waiter] = continuation
      return
    }
    /// 서버는 원본 요약과 현재 제한을 함께 검증한다.
    let request = RecommendationDetailRequest(
      detailContext: search.context,
      placeID: key.placeID,
      activityID: key.activityID,
      hiddenPlaceIDs: self.hidden.sorted(),
      allowPersonalization: search.consent
    )
    /// 늦게 도착한 취소 전 응답과 새 요청을 구분한다.
    let id = UUID()
    /// 뒤늦게 완료된 응답은 현재 대기자를 변경할 수 없다.
    let task = Task {
      /// 각 대기자가 동일한 성공 또는 실패를 받는다.
      let result: Result<RecommendationDetail, Error>
      do {
        try Task.checkCancellation()
        /// 네트워크에서 받은 원본 설명이다.
        let detail = try await self.service.detail(request)
        guard self.pending[key]?.id == id else { return }
        _ = try self.visible(detail, key: key, search: search)
        self.saved[key] = detail
        result = .success(detail)
      } catch {
        result = .failure(error)
      }
      guard self.pending[key]?.id == id,
        let pending = self.pending.removeValue(forKey: key) else { return }
      for caller in pending.waiters.values { caller.resume(with: result) }
    }
    self.pending[key] = Pending(id: id, task: task, waiters: [waiter: continuation])
  }

  /// 마지막 대기자가 사라지면 공유 중인 전송도 취소한다.
  ///
  /// - Parameters:
  ///   - key: 취소할 활동이다.
  ///   - waiter: 개별 호출 ID이며 생략하면 전부 취소한다.
  private func cancel(_ key: Key, waiter: UUID? = nil) {
    if let waiter {
      self.pending[key]?.waiters.removeValue(forKey: waiter)?.resume(throwing: CancellationError())
      guard self.pending[key]?.waiters.isEmpty == true else { return }
    }
    guard let entry = self.pending.removeValue(forKey: key) else { return }
    entry.task.cancel()
    for caller in entry.waiters.values { caller.resume(throwing: CancellationError()) }
  }
}

// MARK: - 검색 결과 재검증

/// 검색 당시의 전체 후보와 원래 마감으로 현재 활동 가능 여부를 판단한다.
private extension RecommendationDetailCache {
  /// 현재 시간에 선택한 활동을 완료할 수 있는지 공통 판정으로 확인한다.
  ///
  /// - Parameters:
  ///   - key: 검사할 장소와 활동이다.
  ///   - search: 최초 마감과 전체 후보를 포함한 검색이다.
  ///   - date: 현재 출발 시각이다.
  /// - Returns: 검증된 현장 활동 시간(초)이다.
  /// - Throws: 잘못된 대상과 활동 만료를 구분한다.
  private func activity(_ key: Key, search: Search, at date: Date) throws -> Int {
    guard !self.hidden.contains(key.placeID),
      let place = search.places.first(where: { $0.id == key.placeID }),
      let activity = place.recommendation, activity.activityID == key.activityID,
      let walk = activity.walkingDurationSeconds, walk >= 0,
      let duration = activity.estimatedDurationSeconds, duration > 0,
      let latest = activity.latestArrivalAt else { throw RecommendationDetailError.invalidRequest }
    /// 목록에서 받은 편도 시간과 입장 구간을 다시 사용한다.
    let timing = ActivityTiming(
      departureAt: date,
      walkingSeconds: walk,
      activitySeconds: duration,
      earliestArrivalAt: activity.earliestArrivalAt,
      latestArrivalAt: latest,
      deadline: search.deadline
    )
    guard timing.isFeasible else { throw RecommendationDetailError.expired }
    return duration
  }

  /// 선택이 만료되면 중단하고 비교만 만료되면 해당 비교만 빼고 반환한다.
  ///
  /// - Parameters:
  ///   - detail: 저장 또는 표시할 설명이다.
  ///   - key: 설명 대상이다.
  ///   - search: 요청에 사용한 검색이다.
  /// - Returns: 현재 표시 가능한 상세 설명이다.
  /// - Throws: 활동 만료, 응답 불일치 또는 시간 합계 오류를 전달한다.
  private func visible(
    _ detail: RecommendationDetail,
    key: Key,
    search: Search
  ) throws -> RecommendationDetail {
    /// 선택과 비교 모두 같은 출발 시각으로 검사한다.
    let date = self.now()
    /// 잘못된 큰 분 값도 덧셈 오버플로 없이 확인한다.
    var seconds = try self.activity(key, search: search, at: date)
    for step in detail.steps {
      guard step.minutes > 0, step.minutes <= seconds / 60 else {
        throw RecommendationDetailError.invalidResponse
      }
      seconds -= step.minutes * 60
    }
    guard seconds == 0, detail.placeID == key.placeID, detail.activityID == key.activityID,
      search.consent || detail.personalization == nil else {
      throw RecommendationDetailError.invalidResponse
    }
    return RecommendationDetail(
      placeID: key.placeID,
      activityID: key.activityID,
      reason: detail.reason,
      steps: detail.steps,
      personalization: detail.personalization,
      comparisons: detail.comparisons.filter {
        /// 현재 목록에서 동일한 활동이 여전히 유효해야 한다.
        let other = Key(placeID: $0.placeID, activityID: $0.activityID)
        return (try? self.activity(other, search: search, at: date)) != nil
      },
      keywords: detail.keywords
    )
  }
}
