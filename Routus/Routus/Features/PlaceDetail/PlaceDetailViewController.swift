import UIKit

/// 장소 상세 정보를 표시하고 즐겨찾기와 길찾기 요청을 전달합니다.
final class PlaceDetailViewController: UIViewController {
  /// 상세를 닫으면 함께 취소할 출발지 확인 작업이다.
  let originRequest = WalkingOriginRequest()
  /// 현재 탭에서 길찾기 진입과 안내 시작을 준비하는 객체다.
  weak var walkingCoordinator: MainMapCoordinator?
  /// 지도와 공유하는 위치 서비스다.
  var originService: LocationService?
  /// 길찾기 진입 전까지 상세에서 보관하는 지도다.
  var preparedWalkingMap: MapDisplaying?

  /// 상세 내용을 세로로 스크롤하는 뷰입니다.
  @IBOutlet private weak var scrollView: UIScrollView!
  /// 대표 사진이나 방문 목적별 기본 이미지를 표시합니다.
  @IBOutlet private weak var heroImageView: UIImageView!
  /// 사진 위 버튼이 잘 보이도록 그라데이션을 담는 뷰입니다.
  @IBOutlet private weak var heroFadeView: UIView!
  /// 사진이 사라질 때 상단 버튼과 스크롤 본문을 분리하는 배경이다.
  @IBOutlet private weak var barBackground: UIView!

  /// 이전 화면으로 돌아가는 버튼입니다.
  @IBOutlet private weak var backButton: UIButton!
  /// 선택한 장소를 즐겨찾기에 저장하는 버튼입니다.
  @IBOutlet private weak var favoriteButton: UIButton!
  /// 선택한 장소까지 도보 길찾기를 요청하는 버튼입니다.
  @IBOutlet private weak var routeButton: UIButton!
  /// 실제 주소가 있을 때만 제공하는 복사 버튼이다.
  @IBOutlet private weak var copyButton: UIButton!
  /// 분류와 별점을 글자 크기에 따라 한 줄 또는 두 행으로 표시한다.
  @IBOutlet private weak var metadataStack: UIStackView!
  /// 가로 배치에서 분류와 평점 사이의 여백을 채운다.
  @IBOutlet private weak var metadataSpacer: UIView!
  /// 실제 별점이 있는 장소에서만 표시하는 아이콘이다.
  @IBOutlet private weak var ratingStar: UIImageView!

  /// 장소 이름을 표시합니다.
  @IBOutlet private weak var placeNameLabel: UILabel!
  /// 평점과 리뷰 수를 표시합니다.
  @IBOutlet private weak var ratingLabel: UILabel!
  /// 장소의 분류를 표시합니다.
  @IBOutlet private weak var categoryLabel: UILabel!
  /// 장소 소개를 표시합니다.
  @IBOutlet private weak var summaryLabel: UILabel!
  /// 장소의 주소를 표시합니다.
  @IBOutlet private weak var addressLabel: UILabel!
  /// 영업시간을 표시합니다.
  @IBOutlet private weak var openingHoursLabel: UILabel!
  /// 1인당 가격을 표시합니다.
  @IBOutlet private weak var priceLabel: UILabel!
  /// 거리를 알 수 없으면 숨기는 직선거리 행입니다.
  @IBOutlet private weak var distanceRow: UIStackView!
  /// 검색 기준점에서 장소까지의 직선거리를 표시합니다.
  @IBOutlet private weak var distanceLabel: UILabel!

  /// 미니 지도와 위치 안내를 담는 영역입니다.
  @IBOutlet private weak var mapContainer: UIView!
  /// 지도를 표시할 수 없을 때 안내 문구를 담는 영역입니다.
  @IBOutlet private weak var mapPlaceholder: UIStackView!
  /// 지도 조회 진행 상태나 실패 이유를 표시합니다.
  @IBOutlet private weak var mapMessageLabel: UILabel!
  /// 지도 중심에 표시할 카테고리별 장소 핀이다.
  @IBOutlet private weak var mapPin: UIImageView!
  /// 핀 끝을 지도 중심에 맞추는 아래쪽 여백 제약이다.
  @IBOutlet private weak var mapPinBottom: NSLayoutConstraint!
  /// 조회한 카카오 지도 이미지를 표시합니다.
  @IBOutlet private weak var mapImageView: UIImageView!

  /// 현재 화면에 적용한 장소와 표시 상태입니다.
  private var viewModel: PlaceDetailViewModel?

  /// 선택한 장소의 저장을 요청하고 실패 시 오류를 전달하는 함수입니다.
  private var onToggleFavorite: ((PlaceDetail) throws -> Bool)?
  /// 저장과 취소 결과를 짧게 표시합니다.
  private let favoriteToast = FavoriteToast()
  /// 선택한 목적지까지 도보 길찾기를 요청하는 함수입니다.
  private var onStartWalkingRoute: ((PlaceDetail) -> Void)?

  /// 장소가 바뀌면 취소할 대표 사진 다운로드 작업입니다.
  private var photoTask: Task<Void, Never>?
  /// 주소 복사 확인 표시를 잠시 후 원래 아이콘으로 되돌린다.
  private var copyFeedbackTask: Task<Void, Never>?
  /// 이전 지도 응답이 새 장소를 덮어쓰지 않도록 취소할 수 있는 조회 작업입니다.
  private var mapTask: Task<Void, Never>?
  /// 주소 검색과 미니 지도 조회에 공통 카카오 REST API 키를 사용하는 서비스입니다.
  private lazy var mapService = KakaoStaticMapService(apiKey: KakaoAPIKey.restAPIKey)

  /// 상세 화면을 떠날 때 복원할 내비게이션 바의 숨김 상태입니다.
  private var wasNavigationBarHidden: Bool?
  /// 대표 사진 상단을 어둡게 만드는 그라데이션 레이어입니다.
  private let heroFade = CAGradientLayer()

  /// 사진 위에서는 밝은 글자를 사용하고 본문 위에서는 시스템 명암을 따른다.
  override var preferredStatusBarStyle: UIStatusBarStyle {
    (self.barBackground?.alpha ?? 0) > 0.5 ? .default : .lightContent
  }

  /// 상세 화면으로 이동할 때 하단 탭을 숨기도록 설정합니다.
  override func awakeFromNib() {
    super.awakeFromNib()
    self.hidesBottomBarWhenPushed = true
  }

  /// 화면을 꾸미고 전달받은 장소를 표시합니다.
  ///
  /// 장소가 전달되지 않은 경우 첫 번째 샘플을 표시합니다.
  override func viewDidLoad() {
    super.viewDidLoad()
    self.styleScreen()
    /// 화면을 단독으로 열었을 때 사용할 첫 번째 샘플입니다.
    if self.viewModel == nil, let sample = samplePlaces.first {
      self.viewModel = PlaceDetailViewModel(place: sample)
    }
    self.render()
  }

  /// 내비게이션 바와 뒤로 가기를 설정하고 허용된 기기에서 출발지를 준비한다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용할지 나타냅니다.
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    self.prepareWalkingOrigin()
    /// 현재 화면의 내비게이션 바를 관리하는 컨트롤러입니다.
    if let navigationController = self.navigationController {
      self.wasNavigationBarHidden = navigationController.isNavigationBarHidden
      navigationController.setNavigationBarHidden(true, animated: animated)
    }
    self.backButton.isUserInteractionEnabled = self.canGoBack
    self.backButton.accessibilityElementsHidden = !self.canGoBack
    self.backButton.alpha = self.canGoBack ? 1 : 0.65
  }

  /// 상세 전환이 끝나면 다음 길찾기 화면의 지도 엔진을 준비한다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용했는지 나타낸다.
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    self.prepareWalkingMap()
  }

  /// 출발지 확인을 취소하고 상세 진입 전 내비게이션 바 상태를 복원합니다.
  ///
  /// - Parameter animated: 화면 전환에 애니메이션을 적용할지 나타냅니다.
  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    self.cancelWalkingOrigin()
    /// 진입 시 저장한 내비게이션 바의 숨김 상태입니다.
    if !(self.navigationController?.topViewController is WalkingDirectionsViewController),
      let wasNavigationBarHidden = self.wasNavigationBarHidden {
      self.navigationController?.setNavigationBarHidden(wasNavigationBarHidden, animated: animated)
    }
  }

  /// 사진 영역 크기에 맞춰 그라데이션과 상단 배경을 갱신한다.
  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    self.heroFade.frame = self.heroFadeView.bounds
    self.updateBarBackground()
  }

  /// 검색 결과를 상세 화면에 표시하고 저장과 길찾기에 원본 장소를 전달합니다.
  ///
  /// - Parameters:
  ///   - place: 검색 또는 즐겨찾기에서 선택한 장소입니다.
  ///   - isFavorite: 이미 즐겨찾기에 저장한 장소인지 나타냅니다.
  ///   - onToggleFavorite: 원본 장소의 저장 여부를 전환하고 새 상태를 반환합니다.
  ///   - onStartWalkingRoute: 원본 장소까지 도보 길찾기를 요청하는 함수입니다.
  func configure(
    with place: Place,
    isFavorite: Bool = false,
    onToggleFavorite: @escaping (Place) throws -> Bool,
    onStartWalkingRoute: @escaping (Place) -> Void
  ) {
    self.configure(
      with: PlaceDetailViewModel(
        place: PlaceDetail(place),
        distanceMeters: place.distanceMeters,
        coordinate: (place.coordinate.latitude, place.coordinate.longitude),
        isFavorite: isFavorite
      ),
      onToggleFavorite: { _ in try onToggleFavorite(place) },
      onStartWalkingRoute: { _ in onStartWalkingRoute(place) }
    )
  }

  /// 지도나 즐겨찾기에서 선택한 장소와 화면 동작을 전달합니다.
  ///
  /// - Parameters:
  ///   - viewModel: 상세 화면에 표시할 장소와 상태입니다.
  ///   - onToggleFavorite: 장소의 저장 여부를 전환하고 새 상태를 반환합니다.
  ///   - onStartWalkingRoute: 길찾기 요청을 처리하며 생략하면 길안내 입력 화면을 직접 엽니다.
  func configure(
    with viewModel: PlaceDetailViewModel,
    onToggleFavorite: ((PlaceDetail) throws -> Bool)? = nil,
    onStartWalkingRoute: ((PlaceDetail) -> Void)? = nil
  ) {
    self.viewModel = viewModel
    self.onToggleFavorite = onToggleFavorite
    self.onStartWalkingRoute = onStartWalkingRoute
    if self.isViewLoaded {
      self.render()
    }
  }

  // MARK: - Appearance

  /// 사진과 지도, 고정 버튼 및 시스템 글자 크기에 맞춘 정보 배치를 설정한다.
  private func styleScreen() {
    self.scrollView.contentInsetAdjustmentBehavior = .never
    self.scrollView.delegate = self
    self.mapContainer.layer.cornerRadius = 15
    self.mapContainer.clipsToBounds = true
    self.mapContainer.backgroundColor = UIColor { traits in
      if traits.userInterfaceStyle == .dark {
        return UIColor(red: 0.18, green: 0.22, blue: 0.17, alpha: 1)
      }
      return UIColor(red: 0.91, green: 0.93, blue: 0.85, alpha: 1)
    }

    self.heroFade.colors = [UIColor.black.withAlphaComponent(0.55).cgColor, UIColor.clear.cgColor]
    self.heroFade.locations = [0, 0.49]
    self.heroFadeView.layer.addSublayer(self.heroFade)

    self.backButton.accessibilityLabel = "뒤로"
    self.backButton.configuration?.preferredSymbolConfigurationForImage =
      UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
    self.copyButton.accessibilityLabel = "주소 복사"
    self.copyButton.tintColor = .label
    self.copyButton.configuration?.preferredSymbolConfigurationForImage =
      UIImage.SymbolConfiguration(pointSize: 16, weight: .medium)
    self.mapImageView.isAccessibilityElement = true
    self.heroImageView.isAccessibilityElement = true
    self.mapPin.isAccessibilityElement = false
    self.ratingStar.isAccessibilityElement = false
    self.updateMetadataLayout()
    self.registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
      (controller: PlaceDetailViewController, _: UITraitCollection) in
      controller.updateMetadataLayout()
    }
    self.placeNameLabel.accessibilityTraits.insert(.header)
    self.placeNameLabel.font = UIFontMetrics(forTextStyle: .title1).scaledFont(
      for: AppFont.font(size: 28, weight: .bold)
    )
  }

  /// 큰 글씨에서 분류와 리뷰를 각각 한 행에 표시해 가로 공간을 확보한다.
  private func updateMetadataLayout() {
    /// 접근성 글자 크기에서는 가로 여백을 제거한다.
    let stacked = self.traitCollection.preferredContentSizeCategory.isAccessibilityCategory
    self.metadataSpacer.isHidden = stacked
    self.metadataStack.axis = stacked ? .vertical : .horizontal
    self.metadataStack.alignment = stacked ? .fill : .center
  }

  /// 장소별 정보와 접근성 설명을 갱신하고 이전 장소의 복사 표시를 초기화한다.
  private func render() {
    /// 화면에 반영할 상세 상태입니다.
    guard let viewModel = self.viewModel else { return }

    /// 상세 문구와 대표 사진을 표시할 장소입니다.
    let place = viewModel.place
    self.placeNameLabel.text = place.name
    self.ratingStar.isHidden = place.details?.rating == nil
    self.ratingLabel.text = viewModel.ratingSummary
    self.ratingLabel.textColor = self.ratingStar.isHidden ? .secondaryLabel : .label
    self.categoryLabel.text = viewModel.displayText(place.category)
    self.summaryLabel.text = viewModel.displayText(place.details?.summary)
    self.copyFeedbackTask?.cancel()
    self.copyButton.configuration?.image = UIImage(systemName: "doc.on.doc")
    self.copyButton.isHidden = viewModel.address == nil
    self.addressLabel.text = viewModel.address ?? viewModel.missingText
    self.openingHoursLabel.text = viewModel.displayText(place.details?.openingHoursText)
    self.priceLabel.text = viewModel.priceText
    self.distanceLabel.text = viewModel.distanceText
    self.distanceRow.isHidden = viewModel.distanceText == nil
    self.addressLabel.accessibilityLabel = "주소, \(self.addressLabel.text ?? "")"

    /// 화면 읽기 기능으로 안내할 영업시간입니다.
    let openingHours = self.openingHoursLabel.text ?? ""
    self.openingHoursLabel.accessibilityLabel = "영업시간, \(openingHours)"
    self.ratingLabel.accessibilityLabel = self.ratingStar.isHidden
      ? viewModel.ratingSummary
      : "평점, \(viewModel.ratingText)"
    self.renderFavorite(isSaved: viewModel.isFavorite)
    self.renderPhoto(for: place)
    self.renderMap(for: viewModel)
  }

  /// 저장 여부에 따라 빨간 하트 모양과 접근성 안내를 갱신합니다.
  ///
  /// - Parameter isSaved: 이미 즐겨찾기에 저장했는지 나타냅니다.
  private func renderFavorite(isSaved: Bool) {
    /// 저장 여부에 해당하는 하트 아이콘 이름입니다.
    let symbol = isSaved ? "heart.fill" : "heart"
    /// 스토리보드의 버튼에 적용할 빨간 하트 이미지입니다.
    let image = UIImage(systemName: symbol)?
      .withTintColor(.systemRed, renderingMode: .alwaysOriginal)
    self.favoriteButton.configuration?.preferredSymbolConfigurationForImage =
      UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
    self.favoriteButton.configuration?.image = image
    self.favoriteButton.accessibilityLabel = isSaved ? "즐겨찾기 취소" : "즐겨찾기에 저장"
  }

  /// 기본 이미지를 먼저 표시하고 대표 사진을 받으면 교체합니다.
  ///
  /// - Parameter place: 방문 목적과 대표 사진 주소를 제공하는 장소입니다.
  private func renderPhoto(for place: PlaceDetail) {
    self.photoTask?.cancel()

    /// 사진이 없거나 불러오지 못한 경우 사용할 기본 이미지 이름입니다.
    let assetName = place.purpose?.imageAssetName ?? "PlaceDetailRest"
    self.heroImageView.image = PlacePhoto.bundled(
      category: place.category,
      url: place.details?.imageURL,
      defaultAsset: assetName
    )
    self.heroImageView.accessibilityLabel = "\(place.name) 임시 사진"

    /// 대표 사진을 내려받을 주소입니다.
    guard let url = place.details?.imageURL else { return }
    self.photoTask = Task { [weak self] in
      guard let image = await PlacePhoto.load(url), !Task.isCancelled else { return }
      self?.heroImageView.image = image
      if url.scheme != "routus-sample" {
        self?.heroImageView.accessibilityLabel = "\(place.name) 대표 사진"
      }
    }
  }

  /// 이전 지도 요청을 취소하고 좌표 또는 주소로 미니 지도를 표시합니다.
  ///
  /// - Parameter viewModel: 지도 중심과 핀 종류를 결정하는 장소 정보입니다.
  private func renderMap(for viewModel: PlaceDetailViewModel) {
    self.mapTask?.cancel()
    self.mapPin.isHidden = true
    self.mapImageView.image = nil
    self.mapImageView.isHidden = true
    self.mapPlaceholder.isHidden = false
    /// 좌표가 없을 때 검색할 주소입니다.
    let address = viewModel.address
    /// 미니 지도와 안내에 공통으로 사용할 정확한 장소 좌표다.
    let coordinate = viewModel.destinationCoordinate
    guard coordinate != nil || address != nil else {
      self.mapMessageLabel.text = "위치 정보 없음"
      return
    }

    self.mapMessageLabel.text = "카카오맵 불러오는 중…"
    /// 지도 이미지를 요청할 서비스입니다.
    let mapService = self.mapService
    /// 길찾기 도착 핀과 같은 크기로 표시할 카테고리별 장소 핀이다.
    let marker = MapMarkerImageFactory.placeMarker(
      pin: MapPlacePin(category: viewModel.place.category),
      style: .detail
    )
    self.mapPin.image = marker.image
    self.mapPinBottom.constant = marker.image.size.height * (1 - marker.anchor.y)

    /// 지도 접근성 설명에 사용할 장소 이름이다.
    let placeName = viewModel.place.name
    self.mapTask = Task { [weak self] in
      do {
        /// 지도 이미지와 실제로 조회한 중심 좌표입니다.
        let result = try await mapService.mapImage(address: address, coordinate: coordinate)
        try Task.checkCancellation()
        /// 응답 데이터에서 읽은 지도 이미지입니다.
        guard let image = UIImage(data: result.data) else {
          throw KakaoStaticMapService.MapError.invalidResponse
        }
        self?.viewModel?.place.latitude = result.center.latitude
        self?.viewModel?.place.longitude = result.center.longitude
        self?.viewModel?.place.isApproximateLocation = result.isApproximate
        /// 동 중심을 사용한 경우 이를 명시한 지도 설명입니다.
        let caption = result.isApproximate ? "\(placeName) · 동 중심" : placeName
        self?.mapPin.isHidden = false
        self?.mapImageView.image = image
        self?.mapImageView.accessibilityLabel = "\(caption) 주변 카카오맵"
        self?.mapImageView.isHidden = false
        self?.mapPlaceholder.isHidden = true
      } catch KakaoStaticMapService.MapError.locationUnavailable {
        guard !Task.isCancelled else { return }
        self?.mapMessageLabel.text = "주소 위치를 찾지 못했어요."
      } catch {
        guard !Task.isCancelled else { return }
        self?.mapMessageLabel.text = "카카오맵을 불러오지 못했어요."
      }
    }
  }

  // MARK: - Actions

  /// 지도와 연결된 상세 및 단독 상세의 길찾기 전환을 준비한다.
  ///
  /// - Parameters:
  ///   - segue: 길찾기 화면으로의 전환이다.
  ///   - sender: 공통 진입 정보 또는 단독 실행 시의 출발 좌표다.
  override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
    super.prepare(for: segue, sender: sender)
    guard segue.identifier == self.walkingSegueID,
      let editor = segue.destination as? WalkingDirectionsViewController else { return }
    if let entry = sender as? WalkingRouteEntry {
      self.walkingCoordinator?.configureWalkingDirections(
        editor,
        entry: entry,
        map: self.takeWalkingMap(),
        from: self.navigationController
      )
    } else if let origin = sender as? Coordinate, let detail = self.viewModel {
      editor.initialOrigin = origin
      MainMapCoordinator.prepareStandaloneDirections(
        editor,
        detail: detail,
        map: self.takeWalkingMap()
      )
    }
  }

  /// 이전 화면으로 돌아가거나 모달을 닫을 수 있는지 나타냅니다.
  private var canGoBack: Bool {
    /// 이전 화면이 있는지 확인할 내비게이션 컨트롤러입니다.
    if let navigationController = self.navigationController,
      navigationController.viewControllers.first !== self {
      return true
    }
    return self.presentingViewController != nil
  }

  /// 이전 화면으로 돌아가거나 별도로 열린 상세 화면을 닫습니다.
  @IBAction private func goBack() {
    /// 현재 상세 화면을 탐색 목록에서 제거할 컨트롤러입니다.
    if let navigationController = self.navigationController,
      navigationController.viewControllers.first !== self {
      navigationController.popViewController(animated: true)
    } else if self.presentingViewController != nil {
      self.dismiss(animated: true)
    }
  }

  /// 저장소에서 상태 전환이 성공하면 하트와 안내를 갱신합니다.
  @IBAction private func saveFavorite() {
    /// 즐겨찾기에 저장할 장소입니다.
    guard let place = self.viewModel?.place else { return }

    /// 호출한 화면에서 전달한 저장 상태 전환 함수입니다.
    guard let onToggleFavorite = self.onToggleFavorite else {
      self.showMessage("지금은 즐겨찾기를 변경할 수 없어요.")
      return
    }
    do {
      /// 상태 전환 후 실제로 저장되어 있는지 나타냅니다.
      let isSaved = try onToggleFavorite(place)
      self.viewModel?.isFavorite = isSaved
      self.renderFavorite(isSaved: isSaved)
      self.favoriteToast.show(saved: isSaved, in: self.view)
    } catch {
      self.showMessage("즐겨찾기를 변경하지 못했어요. 다시 시도해 주세요.")
    }
  }

  /// 실제 주소를 복사하고 확인 표시와 화면 읽기 안내를 제공한다.
  @IBAction private func copyAddress() {
    guard let address = self.viewModel?.address else { return }
    UIPasteboard.general.string = address
    self.copyFeedbackTask?.cancel()
    self.copyButton.configuration?.image = UIImage(systemName: "checkmark")
    UIAccessibility.post(notification: .announcement, argument: "주소를 복사했어요.")
    self.copyFeedbackTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(1.5))
      guard !Task.isCancelled else { return }
      self?.copyButton.configuration?.image = UIImage(systemName: "doc.on.doc")
    }
  }

  /// 하단 길찾기 버튼을 누르면 출발지를 확인한 뒤 길찾기를 연다.
  @IBAction private func startWalkingRoute() {
    /// 현재 상세 화면에서 선택한 목적지입니다.
    guard let place = self.viewModel?.place else { return }
    /// 메인 지도에서 처리할 길찾기 요청입니다.
    guard let onStartWalkingRoute = self.onStartWalkingRoute else {
      self.confirmWalkingOrigin { [weak self] origin in
        guard let self else { return }
        self.performSegue(withIdentifier: self.walkingSegueID, sender: origin)
      }
      return
    }
    onStartWalkingRoute(place)
  }

  /// 확인 버튼이 있는 안내 창을 표시합니다.
  ///
  /// - Parameter message: 안내 창의 제목으로 표시할 문구입니다.
  private func showMessage(_ message: String) {
    /// 현재 화면 위에 표시할 안내 창입니다.
    let alert = UIAlertController(title: message, message: nil, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "확인", style: .default))
    self.present(alert, animated: true)
  }
}

/// 사진과 본문이 지나갈 때 상단 조작 영역의 가독성을 유지한다.
extension PlaceDetailViewController: UIScrollViewDelegate {
  /// 스크롤 위치에 따라 상단 배경을 갱신한다.
  ///
  /// - Parameter scrollView: 장소 상세 본문을 표시하는 스크롤 뷰다.
  func scrollViewDidScroll(_ scrollView: UIScrollView) {
    self.updateBarBackground()
  }

  /// 사진 하단이 상단 버튼에 닿기 전 32포인트 구간에서 배경을 드러낸다.
  private func updateBarBackground() {
    /// 상단 조작 영역과 사진 하단 사이에 남은 높이(포인트)다.
    let gap = self.heroFadeView.convert(self.heroFadeView.bounds, to: self.barBackground).maxY
      - self.barBackground.bounds.height
    /// 상태 표시줄 명암 전환 지점을 지났는지 확인하기 위한 이전 값이다.
    let wasOpaque = self.barBackground.alpha > 0.5
    self.barBackground.alpha = min(1, max(0, 1 - gap / 32))
    if wasOpaque != (self.barBackground.alpha > 0.5) {
      self.setNeedsStatusBarAppearanceUpdate()
    }
  }
}

/// 길찾기 버튼에 출발지 확인 상태를 표시한다.
extension PlaceDetailViewController: WalkingOriginPresenting {
  /// 출발지 확인 후 실행할 스토리보드 전환 식별자다.
  var walkingSegueID: String {
    return "ShowWalkingDirections"
  }

  /// 현재 위치 확인 중 진행 표시를 붙일 버튼이다.
  var originButton: UIButton {
    return self.routeButton
  }
}
