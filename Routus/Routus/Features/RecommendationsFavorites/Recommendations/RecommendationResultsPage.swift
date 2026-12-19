import Foundation

/// 추천 한 묶음에서 지도와 목록에 함께 공개할 장소를 서버 순서대로 관리한다.
nonisolated struct RecommendationResultsPage: Equatable, Sendable {
  /// 대표 활동 한 개와 대안 두 개를 먼저 보여준다.
  private static let initialCount = 3
  /// 한 묶음에서 공개할 수 있는 최대 장소 수다.
  private static let maximumCount = 10

  /// 아직 펼치지 않은 절약 대안까지 포함한 유효 후보 목록이다.
  private(set) var eligiblePlaces: [Place] = []
  /// 이번 묶음에서 사용자가 관심 없음을 선택한 장소 ID다.
  private(set) var hiddenPlaceIDs: Set<String> = []
  /// 시간 조건을 벗어나 목록과 상세 비교에서 제외한 장소 ID다.
  private(set) var expiredPlaceIDs: Set<String> = []
  /// 더보기로 현재 묶음을 펼쳤는지 나타낸다.
  private(set) var isExpanded = false

  /// 현재 지도와 목록에 같은 번호로 표시할 장소다.
  var visiblePlaces: [Place] {
    self.places(in: self.eligiblePlaces)
  }
  /// 지도에서 공개 이력을 누적할 수 있도록 현재 표시 순서대로 제공하는 ID다.
  var visiblePlaceIDs: [String] {
    self.visiblePlaces.map(\.id)
  }
  /// 더보기를 누르면 추가로 공개할 장소 수다.
  var remainingCount: Int {
    self.eligiblePlaces.count - self.visiblePlaces.count
  }
  /// 현재 묶음에서 한 번 더 펼칠 수 있는지 나타낸다.
  var canExpand: Bool {
    self.canAdvance(count: self.eligiblePlaces.count)
  }

  /// 기존 지도와 미리보기에서 사용할 빈 목록을 만든다.
  init() {}

  /// 검색 응답을 받거나 탐색 상태를 복원할 때 유효한 추천 목록을 만든다.
  ///
  /// - Parameters:
  ///   - places: 서버가 정한 순서의 추천 장소다.
  ///   - deadline: 조건을 제출할 때 정한 마감 시각이다.
  ///   - departureAt: 목록의 모든 후보에 공통으로 적용할 출발 시각이다.
  ///   - hiddenPlaceIDs: 현재 탐색에서 이미 숨긴 장소 ID다.
  ///   - isExpanded: 복원할 묶음이 펼쳐져 있었는지 나타낸다.
  init(
    places: [Place],
    deadline: Date,
    departureAt: Date,
    hiddenPlaceIDs: Set<String> = [],
    isExpanded: Bool = false
  ) {
    self.hiddenPlaceIDs = hiddenPlaceIDs
    self.isExpanded = isExpanded
    self.eligiblePlaces = places.prefix(Self.maximumCount).filter {
      !hiddenPlaceIDs.contains($0.id)
    }
    self.removeExpiredPlaces(departureAt: departureAt, deadline: deadline)
  }

  /// 상세 복귀나 앱 재활성화 시 같은 마감으로 입장과 종료 가능 여부를 다시 확인한다.
  ///
  /// - Parameters:
  ///   - departureAt: 다시 확인하는 시점의 출발 시각이다.
  ///   - deadline: 처음 조건을 제출했을 때 정한 마감 시각이다.
  mutating func removeExpiredPlaces(departureAt: Date, deadline: Date) {
    /// 이번 검사에서 시간 조건을 벗어난 장소를 모은다.
    var expiredIDs = Set<String>()
    self.eligiblePlaces.removeAll { place in
      guard let activity = place.recommendation,
        let walkingSeconds = activity.walkingDurationSeconds,
        let activitySeconds = activity.estimatedDurationSeconds,
        let latestArrivalAt = activity.latestArrivalAt else {
        // 이전 형식의 응답에는 시간 판정에 필요한 값이 없을 수 있다.
        return false
      }

      /// 상세 화면과 같은 기준으로 계산한 활동 일정이다.
      let timing = ActivityTiming(
        departureAt: departureAt,
        walkingSeconds: walkingSeconds,
        activitySeconds: activitySeconds,
        earliestArrivalAt: activity.earliestArrivalAt,
        latestArrivalAt: latestArrivalAt,
        deadline: deadline
      )
      guard !timing.isFeasible else { return false }
      expiredIDs.insert(place.id)
      return true
    }
    self.expiredPlaceIDs.formUnion(expiredIDs)
  }

  /// 공개한 장소를 숨기고 다음 순위의 후보가 빈자리를 채우도록 한다.
  ///
  /// - Parameter placeID: 관심 없음을 선택한 장소 ID다.
  mutating func hide(placeID: String) {
    guard self.visiblePlaceIDs.contains(placeID) else { return }
    self.hiddenPlaceIDs.insert(placeID)
    self.eligiblePlaces.removeAll { $0.id == placeID }
  }

  /// 더보기로 현재 묶음의 나머지 후보를 한 번에 공개한다.
  mutating func expand() {
    self.advance(count: self.eligiblePlaces.count)
  }

  // MARK: - 기존 지도와 미리보기 호환

  /// 전달받은 후보 중 아직 공개하지 않은 장소가 있는지 확인한다.
  ///
  /// - Parameter count: 표시 가능한 전체 장소 수다.
  /// - Returns: 접힌 상태에서 최초 표시 수보다 후보가 많으면 참이다.
  func canAdvance(count: Int) -> Bool {
    !self.isExpanded && count > Self.initialCount
  }

  /// 기존 더보기 호출에서 펼침 상태를 갱신한다.
  ///
  /// - Parameter count: 표시 가능한 전체 장소 수다.
  mutating func advance(count: Int) {
    guard self.canAdvance(count: count) else { return }
    self.isExpanded = true
  }

  /// 기존 호출부가 보유한 후보에 현재 펼침 상태를 적용한다.
  ///
  /// - Parameter places: 표시 가능한 장소를 서버 순서로 담은 목록이다.
  /// - Returns: 처음에는 최대 세 곳, 펼친 뒤에는 최대 열 곳이다.
  func places(in places: [Place]) -> [Place] {
    Array(places.prefix(self.isExpanded ? Self.maximumCount : Self.initialCount))
  }
}
