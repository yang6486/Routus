import Foundation

/// 검색 입력과 최근 검색어의 표시 상태를 관리한다.
final class PlaceSearchViewModel {
  /// 지도와 길찾기에서 각각 전달하는 최근 검색어 저장소다.
  private let store: RecentSearchStore
  /// 기록을 삭제하거나 검색 화면으로 돌아올 때 유지할 입력값이다.
  private var query = ""

  /// 입력값과 일치하는 기록을 최신순으로 보관한다.
  private(set) var keywords: [String] = []
  /// 필터로 가려진 기록을 포함해 삭제할 검색어가 있는지 나타낸다.
  private(set) var hasHistory = false

  /// 새 검색 화면은 빈 입력과 전체 기록으로 시작한다.
  ///
  /// - Parameter store: 해당 화면의 최근 검색어 저장소다.
  init(store: RecentSearchStore) {
    self.store = store
    self.reload()
  }

  /// 직접 입력과 최근 검색어 및 추천 키워드에 동일한 공백 규칙을 적용한다.
  ///
  /// - Parameter text: 선택하거나 입력한 검색어다.
  /// - Returns: 앞뒤 공백을 제외한 검색어이며 빈 입력이면 nil이다.
  func keyword(for text: String) -> String? {
    /// 검색어 안쪽의 띄어쓰기는 유지한다.
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }

  /// 현재 입력값에 맞는 최근 검색어만 표시한다.
  ///
  /// - Parameter text: 검색 바에 입력한 문자열이다.
  func filter(by text: String) {
    self.query = self.keyword(for: text) ?? ""
    self.reload()
  }

  /// 저장된 기록을 다시 읽고 현재 입력값을 적용한다.
  func reload() {
    /// 화면에서 필터링하기 전의 전체 기록이다.
    let history = self.store.keywords()
    self.hasHistory = !history.isEmpty
    self.keywords = self.query.isEmpty ? history : history.filter {
      $0.localizedCaseInsensitiveContains(self.query)
    }
  }

  /// 필터링된 행의 위치 대신 실제 검색어로 기록을 삭제한다.
  ///
  /// - Parameter keyword: 삭제할 검색어다.
  /// - Returns: 저장소에서 해당 기록을 삭제했으면 참이다.
  func remove(_ keyword: String) -> Bool {
    /// 스와이프 동작의 완료 여부다.
    let removed = self.store.remove(keyword)
    self.reload()
    return removed
  }

  /// 입력값은 유지하고 가려진 기록까지 모두 지운다.
  func removeAll() {
    self.store.removeAll()
    self.reload()
  }
}
