import Foundation

/// 기기 검색 기록과 지역 선택에 사용할 이름을 확인한다.
extension Checks {
  /// 빈 입력, 보관 상한, 필터 상태의 삭제와 재진입을 확인한다.
  ///
  /// - Throws: 검색 기록의 순서나 삭제 결과가 예상과 다르면 실패한다.
  static func checkPlaceSearchHistory() throws {
    /// 실제 앱의 검색 기록과 분리된 테스트 저장소 이름이다.
    let suite = "Routus.PlaceSearch.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suite) else {
      throw Failure(description: "테스트 저장소 생성 실패")
    }
    defer { defaults.removePersistentDomain(forName: suite) }

    /// 지도에서 검색어를 저장할 때 사용하는 저장소다.
    let store = RecentSearchStore(defaults: defaults)
    /// 새로 연 검색 화면의 상태다.
    let model = PlaceSearchViewModel(store: store)
    try check(!model.hasHistory && model.keywords.isEmpty, "초기 기록")
    try check(model.keyword(for: "  \n") == nil, "빈 검색어 제출")
    try check(model.keyword(for: "  서울 숲  ") == "서울 숲", "공백 처리")
    for keyword in ["성수역", "책방", "공원", "Cafe", "전시", "카페", "CAFE"] {
      store.add(keyword)
    }
    model.reload()
    try check(model.keywords == ["CAFE", "카페", "전시", "공원", "책방"], "최근 5개 순서")
    model.filter(by: "  af ")
    try check(model.keywords == ["CAFE"], "대소문자 무시")
    model.filter(by: "공")
    try check(model.keywords == ["공원"] && model.remove("공원"), "필터 중 개별 삭제")
    try check(model.hasHistory && model.keywords.isEmpty, "일치하는 기록이 없는 상태")

    /// 새 화면은 직전 입력을 비우고 기기에 남은 기록을 표시한다.
    let reopened = PlaceSearchViewModel(store: RecentSearchStore(defaults: defaults))
    try check(reopened.keywords == ["CAFE", "카페", "전시", "책방"], "재진입 후 검색 기록")
    reopened.filter(by: "책")
    reopened.removeAll()
    try check(!reopened.hasHistory && store.keywords().isEmpty, "필터 중 전체 삭제")
  }

  /// 지역 선택으로 연결할 검색어와 일반 장소 검색어를 구분한다.
  ///
  /// - Throws: 지역 이름이나 주소를 놓치거나 일반 검색을 가로채면 실패한다.
  static func checkRegionKeywords() throws {
    /// 노선 정보가 붙은 역 후보이다.
    let station = SearchRegion(id: "station", name: "성수역 2호선", center: self.start)
    /// 시·구를 함께 표시할 동네 후보이다.
    let town = SearchRegion(id: "town", name: "성수동", center: self.end, subtitle: "서울 성동구")
    try check(station.matchesSearchKeyword("성수역"), "역 이름 검색")
    try check(town.matchesSearchKeyword("성수"), "동 이름 검색")
    try check(town.matchesSearchKeyword("서울 성동구 성수동"), "시·구 포함 검색")
    try check(!town.matchesSearchKeyword("성수 카페"), "장소 검색과 지역 선택 구분")
  }
}
