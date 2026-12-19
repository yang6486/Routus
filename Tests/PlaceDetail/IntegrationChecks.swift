import UIKit

/// 일반·추천 상세에서 같은 장소를 선택해 공유와 길찾기, 복귀를 대조한다.
extension IntegrationChecks {
  /// 실제 저장소를 임시 기기에 만들고 두 상세 화면을 차례대로 검사한다.
  ///
  /// - Throws: 저장소나 화면 전환이 실패하면 검사를 중단한다.
  func run() async throws {
    /// 테스트 기기 외부의 즐겨찾기는 사용하지 않는다.
    let store = try CoreDataFavoritesStore()
    /// 일반 검색에서 선택한 장소다.
    let place = self.place(recommended: false)
    /// 지도 링크에 정확한 좌표를 포함한다.
    let share = PlaceShareContent(
      name: place.name,
      address: place.details?.address,
      coordinate: place.coordinate
    )
    self.record(
      share.text == "온기 전시실\n성수동\nhttps://map.kakao.com/link/map/37.54,127.05",
      "장소명·주소·위도·경도 순서"
    )
    /// 주소와 좌표가 없을 때 잘못된 지도 링크를 만들지 않는다.
    let missing = PlaceShareContent(name: place.name, address: "  ", coordinate: nil)
    self.record(missing.text == place.name, "미확인 위치 생략")

    try await self.checkPlace(place, store: store)
    try await self.checkSavedPlace(place, store: store)
    try await self.checkRecommendation(self.place(recommended: true), store: store)
  }

  /// 소개글 펼침과 사진 재시도를 검증할 장소를 만든다.
  ///
  /// - Parameter recommended: 추천 활동이 포함되면 참이다.
  /// - Returns: 실제 사용자 정보가 없는 테스트 장소다.
  private func place(recommended: Bool) -> Place {
    return Place(
      id: "test-place",
      name: "온기 전시실",
      category: "전시장",
      coordinate: Coordinate(latitude: 37.54, longitude: 127.05),
      distanceMeters: 345,
      details: PlaceDetails(
        address: "성수동",
        summary: String(repeating: "전시장 내부에서 그림을 감상해요. ", count: 20),
        imageURL: recommended ? nil : URL(string: "https://example.invalid/photo"),
        rating: nil,
        reviewCount: nil,
        openingHoursText: nil,
        priceKRWPerPerson: 0
      ),
      recommendation: recommended ? Recommendation(
        activityName: "그림 감상",
        reason: "실내 전시",
        estimatedDurationSeconds: 1800,
        estimatedCostKRWPerPerson: 0
      ) : nil
    )
  }

  /// 일반 상세에서 지도와 사진을 동시에 재시도한 뒤 닫는다.
  ///
  /// - Parameters:
  ///   - place: 검색 결과의 원본 장소다.
  ///   - store: 일반·추천 상세에 연결할 저장소다.
  /// - Throws: 요청이나 화면이 제한 시간 내에 준비되지 않으면 실패한다.
  private func checkPlace(_ place: Place, store: CoreDataFavoritesStore) async throws {
    /// 메인 지도에서 여는 실제 스토리보드다.
    let screen = UIStoryboard(name: "PlaceDetail", bundle: nil)
      .instantiateViewController(withIdentifier: "PlaceDetail") as! PlaceDetailViewController
    /// 길찾기 버튼이 전달한 장소다.
    var destination: Place?
    screen.configure(
      with: place,
      onToggleFavorite: { try store.toggleFavorite($0) },
      onStartWalkingRoute: { destination = $0 }
    )
    self.navigation.pushViewController(screen, animated: false)
    try await self.wait { screen.viewIfLoaded?.window != nil }
    /// 지도 재시도 버튼이다.
    let map = screen.value(forKey: "mapRetryButton") as! UIButton
    /// 사진 상태 표시를 담당하는 버튼이다.
    let photo = screen.value(forKeyPath: "heroImageView.statusButton") as! UIButton
    self.write("일반 상세 · 사진과 지도 오류 대기")
    try await self.wait { !map.isHidden && photo.configuration?.title == "사진 다시 불러오기" }
    try await self.checkControls(screen, store: store, place: place)
    self.record(destination == place, "일반 상세의 길찾기 목적지 일치")

    DetailProtocol.stopped.removeAll()
    for button in [map, photo] {
      button.sendActions(for: .touchUpInside)
      button.sendActions(for: .touchUpInside)
    }
    /// 사진과 지도만 요청하고 상세 설명을 별도로 요청하지 않아야 한다.
    let expected = ["/photo": 2, "/v2/maps/staticmap": 2]
    self.write("일반 상세 · 재시도 대기")
    try await self.wait {
      expected.keys.allSatisfy { DetailProtocol.requests[$0, default: 0] >= 2 }
    }
    self.close(screen)
    try await self.wait { DetailProtocol.stopped.isSuperset(of: expected.keys) }
    self.record(DetailProtocol.requests == expected, "연속 재시도 중복 및 추가 HTTP 요청 없음")
    self.record(map.isHidden && !photo.isUserInteractionEnabled, "종료 후 재시도 두 건 취소 및 오류 재표시 방지")
  }

  /// 저장소에서 다시 읽은 장소가 같은 하트와 길찾기 목적지로 연결되는지 확인한다.
  ///
  /// - Parameters:
  ///   - place: 저장할 일반 장소다.
  ///   - store: 상세와 공유하는 기기 저장소다.
  /// - Throws: 저장소 조회나 화면 전환이 실패하면 오류를 전달한다.
  private func checkSavedPlace(_ place: Place, store: CoreDataFavoritesStore) async throws {
    try store.save(place, recommendation: nil)
    guard let saved = try store.loadFavorites().first?.place else {
      self.record(false, "저장한 장소 복원")
      return
    }

    /// 즐겨찾기에서 복원한 일반 상세다.
    let screen = UIStoryboard(name: "PlaceDetail", bundle: nil)
      .instantiateViewController(withIdentifier: "PlaceDetail") as! PlaceDetailViewController
    /// 하단 버튼이 전달한 실제 장소다.
    var destination: Place?
    screen.configure(
      with: saved,
      isFavorite: try store.isFavorite(saved),
      onToggleFavorite: { try store.toggleFavorite($0) },
      onStartWalkingRoute: { destination = $0 }
    )
    self.navigation.pushViewController(screen, animated: false)
    try await self.wait { screen.viewIfLoaded?.window != nil }
    /// 저장된 장소의 하트 버튼이다.
    let heart = screen.value(forKey: "favoriteButton") as! UIButton
    /// 저장된 장소의 길찾기 버튼이다.
    let route = screen.value(forKey: "routeButton") as! UIButton
    self.record(heart.accessibilityLabel == "즐겨찾기 취소", "저장한 장소의 하트 복원")
    route.sendActions(for: .touchUpInside)
    self.record(destination == place, "즐겨찾기 복원 후 목적지와 상세 일치")
    heart.sendActions(for: .touchUpInside)
    self.record(try store.loadFavorites().isEmpty, "복원한 장소 해제")
    self.close(screen)
    try await self.wait { screen.viewIfLoaded?.window == nil }
  }

  /// 이전 지도의 응답과 상세 종료 후의 타임아웃이 화면을 바꾸지 않는지 검사한다.
  ///
  /// - Parameters:
  ///   - place: 추천 활동을 포함하는 장소다.
  ///   - store: 즐겨찾기를 기록할 기기 저장소다.
  /// - Throws: 저장이나 화면 전환이 실패하면 오류를 전달한다.
  private func checkRecommendation(_ place: Place, store: CoreDataFavoritesStore) async throws {
    /// 추천 결과에서 여는 실제 화면이다.
    let screen = UIStoryboard(name: "RecommendationDetail", bundle: nil)
      .instantiateViewController(withIdentifier: "RecommendationDetail")
      as! RecommendationDetailViewController
    /// 재시도 전후 지도 객체를 별도로 유지한다.
    var maps: [DetailMap] = []
    /// 길찾기 요청으로 전달된 원본 장소다.
    var destination: Place?
    screen.viewModel = RecommendationDetailViewModel(place: place, store: store)
    screen.onPreviewWalkingRoute = { destination = $0 }
    screen.makeMapDisplay = {
      /// SDK에 접속하지 않는 지도 대역이다.
      let map = DetailMap()
      maps.append(map)
      return map
    }
    self.navigation.pushViewController(screen, animated: false)
    try await self.wait { maps.first?.active == true }
    /// 지도 실패 시 표시할 재시도 버튼이다.
    let retry = screen.value(forKey: "mapRetryButton") as! UIButton
    maps[0].delegate?.mapDisplay(maps[0], didFailWith: "offline")
    self.record(!retry.isHidden, "추천 지도 오류에서 재시도 표시")
    try await self.checkControls(screen, store: store, place: place)
    self.record(destination == place, "지도 오류 중에도 추천 목적지 전달")
    retry.sendActions(for: .touchUpInside)
    retry.sendActions(for: .touchUpInside)
    guard maps.count == 2 else {
      self.record(false, "재시도 시 지도 한 번만 교체")
      return
    }
    screen.mapDisplay(maps[0], didFailWith: "late")
    self.record(maps[0].delegate == nil && !maps[0].active && retry.isHidden, "이전 지도 오류 무시")
    self.record(maps[1].content.markers.first?.id == place.id, "새 지도에 선택한 장소 복원")
    self.write("추천 상세 · 열린 화면의 15초 무응답 확인")
    try await Task.sleep(for: .seconds(16))
    self.record(!retry.isHidden && maps[1].active, "열린 화면에서는 제한 시간 후 재시도 표시")
    retry.sendActions(for: .touchUpInside)
    guard maps.count == 3, maps[2].active, retry.isHidden else {
      self.record(false, "제한 시간 경과 후 지도 재시도")
      return
    }

    self.close(screen)
    self.write("추천 상세 · 종료 후 15초 제한 시간 경과 확인")
    try await Task.sleep(for: .seconds(16))
    self.record(
      screen.viewIfLoaded?.window == nil && !maps[2].active && retry.isHidden,
      "지도 일시정지 및 종료 후 타임아웃 무시"
    )
  }
}

/// 두 스토리보드에 연결된 공통 버튼의 실제 동작을 확인한다.
extension IntegrationChecks {
  /// 화면에 표시된 버튼이 다른 버튼에 가리지 않고 입력을 받는지 검사한다.
  ///
  /// - Parameters:
  ///   - button: 터치할 버튼이다.
  ///   - view: 화면의 기준 뷰다.
  /// - Returns: 버튼 중심을 눌러 해당 동작을 실행할 수 있으면 참이다.
  private func tappable(_ button: UIButton, in view: UIView) -> Bool {
    /// 터치 영역을 화면 기준으로 환산한다.
    let frame = button.convert(button.bounds, to: view)
    /// 버튼의 중심 좌표다.
    let center = CGPoint(x: frame.midX, y: frame.midY)
    return button.isEnabled && frame.width >= 44 && frame.height >= 44
      && view.hitTest(center, with: nil) === button
  }

  /// 소개 길이와 화면 테마를 바꾸고 저장·공유·길찾기 버튼을 누른다.
  ///
  /// - Parameters:
  ///   - screen: 일반 또는 추천 상세 화면이다.
  ///   - store: 하트를 누른 결과를 조회할 저장소다.
  ///   - place: 화면에 전달한 원본 장소다.
  /// - Throws: 저장소 조회 또는 공유 창 표시가 실패하면 오류를 전달한다.
  func checkControls(
    _ screen: UIViewController,
    store: CoreDataFavoritesStore,
    place: Place
  ) async throws {
    /// 접근성 이름이 설정된 상단 공유 버튼이다.
    guard let share = screen.view.subviews.compactMap({ $0 as? UIButton })
      .first(where: { $0.accessibilityLabel == "장소 공유" }) else {
      self.record(false, "공유 버튼 누락")
      return
    }
    /// 현재 장소의 저장 상태를 나타낸다.
    let heart = screen.value(forKey: "favoriteButton") as! UIButton
    /// 상세 유형에 맞는 길찾기 버튼이다.
    let key = place.recommendation == nil ? "routeButton" : "walkingButton"
    /// 스크롤 영역과 분리된 하단 버튼이다.
    let route = screen.value(forKey: key) as! UIButton
    /// 긴 소개를 펼치는 실제 스택이다.
    let summary = screen.value(forKey: "summaryView") as! PlaceSummaryView
    /// 본문 레이블이다.
    let label = summary.value(forKey: "summaryLabel") as! UILabel
    /// 접힘 상태를 바꿀 버튼이다.
    let toggle = summary.value(forKey: "toggleButton") as! UIButton
    screen.view.layoutIfNeeded()
    /// 펼치기 전 하단 버튼의 위치다.
    let frame = route.convert(route.bounds, to: screen.view)
    self.record(!toggle.isHidden && label.numberOfLines == 4, "긴 소개 4줄 미리보기")
    toggle.sendActions(for: .touchUpInside)
    screen.view.layoutIfNeeded()
    self.record(
      label.numberOfLines == 0 && frame == route.convert(route.bounds, to: screen.view)
        && self.tappable(route, in: screen.view),
      "소개를 펼쳐도 길찾기 위치 유지"
    )
    toggle.sendActions(for: .touchUpInside)
    self.record(label.numberOfLines == 4, "소개 다시 접기")
    screen.traitOverrides.preferredContentSizeCategory = .accessibilityLarge
    screen.view.layoutIfNeeded()
    self.record(
      !toggle.isHidden && self.tappable(route, in: screen.view),
      "큰 글씨에서 더보기와 길찾기 유지"
    )
    screen.traitOverrides.remove(UITraitPreferredContentSizeCategory.self)
    for style in [UIUserInterfaceStyle.light, .dark] {
      screen.overrideUserInterfaceStyle = style
      screen.view.layoutIfNeeded()
      self.record(
        self.tappable(share, in: screen.view) && self.tappable(heart, in: screen.view)
          && !share.frame.intersects(heart.frame),
        "공유와 하트 터치 영역 분리 · \(style == .dark ? "다크" : "라이트")"
      )
    }
    heart.sendActions(for: .touchUpInside)
    self.record(try store.isFavorite(place), "즐겨찾기 저장")
    share.sendActions(for: .touchUpInside)
    try await self.wait { screen.presentedViewController is UIActivityViewController }
    try await self.wait { screen.transitionCoordinator == nil }
    screen.dismiss(animated: false)
    try await self.wait { screen.presentedViewController == nil }
    self.record(try store.loadFavorites().count == 1, "공유 취소 후 저장 유지")
    heart.sendActions(for: .touchUpInside)
    self.record(try store.loadFavorites().isEmpty, "즐겨찾기 해제")
    route.sendActions(for: .touchUpInside)
  }

  /// 뒤로가기 버튼을 눌러 이전 화면으로 복귀한다.
  ///
  /// - Parameter screen: 닫을 상세 화면이다.
  func close(_ screen: UIViewController) {
    /// 스토리보드에 연결된 뒤로가기 버튼이다.
    let back = screen.value(forKey: "backButton") as! UIButton
    self.record(self.tappable(back, in: screen.view), "뒤로가기 터치 가능")
    back.sendActions(for: .touchUpInside)
    self.record(self.navigation.viewControllers.count == 1, "상세 종료 및 이전 화면 복귀")
  }
}
