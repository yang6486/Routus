import UIKit

/// 하단 탭 구성과 탭별 Coordinator 연결을 맡는 최상위 Coordinator.
final class AppCoordinator {
  /// 하단 탭의 종류와 순서를 나타낸다.
  private enum Tab: Int {
    /// 메인 지도가 있는 홈 탭.
    case home
    /// 저장한 장소를 보여주는 즐겨찾기 탭.
    case favorites
    /// 마이페이지 탭.
    case my
  }

  /// Main.storyboard가 만든 하단 탭 바 컨트롤러.
  private let tabBarController: UITabBarController
  /// 앱 전체에서 공유하는 서비스 묶음.
  private let dependencies: AppDependencies
  /// 홈 탭의 화면 전환을 맡는 Coordinator.
  private var mainMapCoordinator: MainMapCoordinator?

  /// 탭 바 컨트롤러와 서비스 묶음으로 Coordinator를 만든다.
  ///
  /// - Parameters:
  ///   - tabBarController: 하단 탭 바 컨트롤러.
  ///   - dependencies: 앱 전체에서 공유하는 서비스 묶음.
  init(tabBarController: UITabBarController, dependencies: AppDependencies) {
    self.tabBarController = tabBarController
    self.dependencies = dependencies
  }

  /// 지도와 즐겨찾기 탭에 같은 저장소와 화면 전환을 연결한다.
  func start() {
    guard let homeNavigation = self.navigationController(for: .home),
          let mapViewController = homeNavigation.viewControllers.first as? MainMapViewController
    else {
      return
    }

    /// 홈 탭에 연결할 메인 지도 Coordinator.
    let coordinator = MainMapCoordinator(
      navigationController: homeNavigation,
      dependencies: self.dependencies
    )
    coordinator.onShowHome = { [weak self] in
      self?.tabBarController.selectedIndex = Tab.home.rawValue
    }
    coordinator.start(with: mapViewController)
    self.mainMapCoordinator = coordinator
    self.installFavoritesTab(using: coordinator)
    self.installMyPageSettings()
    self.configureTabBarItems()
  }

  // MARK: Private

  /// 가운데 탭에 즐겨찾기를 연결하고 목록에서 선택한 장소의 상세를 엽니다.
  ///
  /// - Parameter coordinator: 공통 장소 상세에 데이터와 길찾기 동작을 전달합니다.
  private func installFavoritesTab(using coordinator: MainMapCoordinator) {
    /// 메인 스토리보드의 참조가 생성한 즐겨찾기 목록입니다.
    guard let favorites = self.navigationController(for: .favorites)?
      .viewControllers.first as? FavoritesViewController else { return }
    favorites.viewModel = FavoritesViewModel(store: self.dependencies.favoritesStore)
    favorites.coordinator = coordinator
  }

  /// 마이페이지에 위치 권한 조회와 탭 언어 갱신을 연결한다.
  private func installMyPageSettings() {
    guard let myPage = self.navigationController(for: .my)?
      .viewControllers.first as? MyPageViewController else { return }
    myPage.locationAuthorization = self.dependencies.locationService
    myPage.onLanguageChange = { [weak self] in self?.updateTabBarTitles() }
  }

  /// 탭에 해당하는 내비게이션 컨트롤러를 찾는다.
  ///
  /// - Parameter tab: 찾을 탭.
  /// - Returns: 탭에 해당하는 내비게이션 컨트롤러. 없으면 nil이다.
  private func navigationController(for tab: Tab) -> UINavigationController? {
    guard let controllers = self.tabBarController.viewControllers,
          controllers.indices.contains(tab.rawValue)
    else {
      return nil
    }
    return controllers[tab.rawValue] as? UINavigationController
  }

  /// 탭 아이콘과 탭 및 내비게이션 제목의 글꼴을 설정한다.
  private func configureTabBarItems() {
    /// 탭과 기본·선택 아이콘 이름 묶음이다.
    let items: [(Tab, String, String)] = [
      (.home, "map", "map.fill"),
      (.favorites, "heart", "heart.fill"),
      (.my, "person", "person.fill")
    ]
    for (tab, symbol, selectedSymbol) in items {
      guard let navigation = self.navigationController(for: tab) else { continue }
      navigation.navigationBar.titleTextAttributes = [
        .font: RoutusTypography.font(size: 17, weight: .semibold)
      ]
      navigation.navigationBar.largeTitleTextAttributes = [
        .font: RoutusTypography.font(size: 34, weight: .bold)
      ]
      /// 아이콘과 제목을 표시할 탭 항목이다.
      let item = UITabBarItem(
        title: nil,
        image: UIImage(systemName: symbol),
        selectedImage: UIImage(systemName: selectedSymbol)
      )
      item.setTitleTextAttributes(
        [.font: RoutusTypography.font(size: 10, weight: .medium)],
        for: .normal
      )
      item.setTitleTextAttributes(
        [.font: RoutusTypography.font(size: 10, weight: .semibold)],
        for: .selected
      )
      navigation.tabBarItem = item
    }
    self.updateTabBarTitles()
  }

  /// 선택한 언어를 기존 탭 항목의 이름에 반영한다.
  private func updateTabBarTitles() {
    self.navigationController(for: .home)?.tabBarItem.title = MyPagePreferences.text("tab.home")
    self.navigationController(for: .favorites)?.tabBarItem.title =
      MyPagePreferences.text("tab.favorites")
    self.navigationController(for: .my)?.tabBarItem.title = MyPagePreferences.text("page.title")
  }
}
