import UIKit

// MARK: - 지도에 그릴 내용

/// 지도에 표시할 장소 마커 한 개를 나타낸다.
nonisolated struct MapMarker: Equatable, Sendable {
  /// 마커에 연결된 장소 ID.
  let id: String
  /// 마커를 표시할 좌표.
  let coordinate: Coordinate
  /// 장소 카테고리에 대응하는 핀이다.
  ///
  /// 대응하는 에셋이 없으면 `nil`이다.
  let pin: MapPlacePin?
  /// 선택된 마커인지 여부.
  let isSelected: Bool

  /// 장소의 좌표와 카테고리로 지도 마커를 만든다.
  ///
  /// - Parameters:
  ///   - place: 지도에 표시할 장소다.
  ///   - isSelected: 선택 상태로 표시할지 여부다.
  init(place: Place, isSelected: Bool) {
    self.id = place.id
    self.coordinate = place.coordinate
    self.pin = MapPlacePin(category: place.category)
    self.isSelected = isSelected
  }
}

/// 장소 카테고리에 따라 사용할 지도 핀 에셋이다.
nonisolated enum MapPlacePin: String, CaseIterable, Sendable {
  /// 관광명소 핀이다.
  case attraction = "map-pin-attraction"
  /// 서점 핀이다.
  case bookstore = "map-pin-bookstore"
  /// 카페 핀이다.
  case cafe = "map-pin-cafe"
  /// 행사와 전시 핀이다.
  case event = "map-pin-event"
  /// 여가 시설 핀이다.
  case leisure = "map-pin-leisure"
  /// 공원 핀이다.
  case park = "map-pin-park"
  /// 주점 핀이다.
  case pub = "map-pin-pub"
  /// 음식점 핀이다.
  case restaurant = "map-pin-restaurant"

  /// 장소 검색 응답의 카테고리로 핀을 선택한다.
  ///
  /// 지원하는 카테고리에 해당하지 않으면 초기화에 실패한다.
  ///
  /// - Parameter category: 검색 응답에 포함된 장소 카테고리 이름이다.
  init?(category: String) {
    switch category.trimmingCharacters(in: .whitespacesAndNewlines) {
    case "관광명소", "관광 명소", "관광지", "명소":
      self = .attraction
    case "서점", "독립서점", "독립 서점":
      self = .bookstore
    case "카페":
      self = .cafe
    case "행사", "이벤트", "축제", "팝업", "팝업 공간", "전시", "전시장":
      self = .event
    case "여가", "여가시설", "여가 시설", "레저", "문화시설", "문화 시설", "영화관", "박물관", "미술관":
      self = .leisure
    case "공원":
      self = .park
    case "주점", "술집", "바":
      self = .pub
    case "음식점", "식당", "레스토랑":
      self = .restaurant
    default:
      return nil
    }
  }
}

/// 지도에 그려야 할 전체 상태. 같은 값을 여러 번 적용해도 마커가 중복되지 않는다.
nonisolated struct MapContent: Equatable, Sendable {
  /// 표시할 장소 마커 목록.
  var markers: [MapMarker] = []
  /// 표시할 현재 위치. 없으면 nil이다.
  var currentLocation: Coordinate?
  /// 표시할 도보 경로. 없으면 nil이다.
  var route: MapRoutePath?
}

// MARK: - 지도 표시 계약

/// 지도 표시 객체가 화면에 알리는 이벤트를 정의한다.
protocol MapDisplayingDelegate: AnyObject {
  /// 지도 엔진이 준비돼 내용을 그릴 수 있게 됐다.
  ///
  /// - Parameter map: 준비를 마친 지도 표시 객체.
  func mapDisplayDidBecomeReady(_ map: MapDisplaying)

  /// 장소 마커를 탭했음을 알린다.
  ///
  /// - Parameters:
  ///   - map: 이벤트를 보낸 지도 표시 객체.
  ///   - id: 마커에 연결된 장소 ID.
  func mapDisplay(_ map: MapDisplaying, didTapMarkerWith id: String)

  /// 마커가 아닌 빈 지도 영역을 탭했다. 드래그와 확대·축소는 전달하지 않는다.
  ///
  /// - Parameter map: 탭 이벤트를 보낸 지도 표시 객체.
  func mapDisplayDidTapBlankArea(_ map: MapDisplaying)

  /// 사용자가 지도를 직접 이동하거나 확대하기 시작했음을 알린다.
  ///
  /// - Parameter map: 사용자가 조작한 지도다.
  func mapDisplayWillMoveByUser(_ map: MapDisplaying)

  /// 지도 이동이 멈췄음을 알린다.
  ///
  /// - Parameters:
  ///   - map: 이벤트를 보낸 지도 표시 객체.
  ///   - camera: 지도 카메라.
  func mapDisplay(_ map: MapDisplaying, didStopMovingCameraTo camera: MapCamera)

  /// 지도를 쓸 수 없는 오류가 났음을 알린다.
  ///
  /// - Parameters:
  ///   - map: 이벤트를 보낸 지도 표시 객체.
  ///   - message: 사용자에게 보여줄 메시지.
  func mapDisplay(_ map: MapDisplaying, didFailWith message: String)
}

/// 지도 SDK의 뷰와 제스처를 감싸는 계약. ViewModel은 SDK 객체를 알지 못한다.
protocol MapDisplaying: AnyObject {
  /// 지도 이벤트를 전달받는 대상.
  var delegate: MapDisplayingDelegate? { get set }

  /// 현재 지도에서 허용하는 확대 단계 범위다.
  var zoomRange: ClosedRange<Int> { get }

  /// 스토리보드의 지도 영역 안에 지도를 붙인다.
  ///
  /// - Parameter containerView: 지도를 담을 뷰.
  func attach(to containerView: UIView)

  /// 화면 표시 상태와 앱 활성 상태에 맞춰 렌더링을 켜거나 끈다.
  ///
  /// - Parameter isActive: 지도 렌더링을 활성화할지 여부.
  func setActive(_ isActive: Bool)

  /// 지도에 그릴 내용을 반영한다.
  ///
  /// - Parameter content: 지도에 그릴 내용.
  func apply(_ content: MapContent)

  /// 카메라를 지정한 위치와 확대 수준으로 옮긴다.
  ///
  /// - Parameters:
  ///   - camera: 지도 카메라.
  ///   - animated: 애니메이션을 적용할지 여부.
  func moveCamera(to camera: MapCamera, animated: Bool)

  /// 북쪽을 위로 놓고 전체 도보 경로를 보여준다.
  ///
  /// - Parameter viewport: 안내창을 제외한 공간에 맞춘 경로 표시 범위다.
  func fit(_ viewport: WalkingViewport)
}

// MARK: - 지도를 쓸 수 없을 때

/// 카카오맵 SDK를 연결하지 못했거나 앱 키가 없을 때 안내를 보여주는 대체 표시.
final class UnavailableMapDisplay: MapDisplaying {
  /// 지도 이벤트를 전달받는 대상.
  weak var delegate: MapDisplayingDelegate?
  /// 지도를 사용할 수 없을 때는 확대와 축소를 모두 제한한다.
  let zoomRange = 0...0
  /// 지도를 쓸 수 없는 이유를 설명하는 문구.
  private let message: String

  /// 지도를 쓸 수 없는 이유를 담아 만든다.
  ///
  /// - Parameter message: 지도를 쓸 수 없는 이유를 설명하는 문구.
  init(message: String) {
    self.message = message
  }

  /// 컨테이너에 안내 문구를 보여주고 탭 이벤트를 연결한다.
  ///
  /// - Parameter containerView: 지도를 붙일 컨테이너 뷰.
  func attach(to containerView: UIView) {
    /// 안내 문구를 보여줄 레이블.
    let label = UILabel()
    label.translatesAutoresizingMaskIntoConstraints = false
    label.text = self.message
    label.numberOfLines = 0
    label.textAlignment = .center
    label.textColor = .secondaryLabel
    label.font = RoutusTypography.preferred(.footnote)
    label.adjustsFontForContentSizeCategory = true
    label.isAccessibilityElement = true
    containerView.addSubview(label)
    NSLayoutConstraint.activate(
      [
        label.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
        label.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: 32),
        label.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -32)
      ]
    )

    /// 빈 곳 탭을 감지하는 제스처.
    let tap = UITapGestureRecognizer(target: self, action: #selector(self.containerDidTap))
    containerView.addGestureRecognizer(tap)

    DispatchQueue.main.async { [weak self] in
      guard let self = self else {
        return
      }
      self.delegate?.mapDisplayDidBecomeReady(self)
    }
  }

  /// 렌더링할 지도가 없어 아무것도 하지 않는다.
  ///
  /// - Parameter isActive: 렌더링을 켤지 여부.
  func setActive(_ isActive: Bool) {}

  /// 그릴 지도가 없어 아무것도 하지 않는다.
  ///
  /// - Parameter content: 지도에 그릴 내용.
  func apply(_ content: MapContent) {}

  /// 움직일 지도가 없어 아무것도 하지 않는다.
  ///
  /// - Parameters:
  ///   - camera: 지도 카메라.
  ///   - animated: 애니메이션을 적용할지 여부.
  func moveCamera(to camera: MapCamera, animated: Bool) {}

  /// 맞출 지도가 없어 아무것도 하지 않는다.
  ///
  /// - Parameter viewport: 도보 경로의 표시 범위다.
  func fit(_ viewport: WalkingViewport) {}

  /// 안내 영역을 누르면 빈 지도 탭으로 전달한다.
  @objc private func containerDidTap() {
    self.delegate?.mapDisplayDidTapBlankArea(self)
  }
}

// MARK: - 마커 이미지

/// 지도 마커와 현재 위치 점에 쓰는 이미지를 만든다.
enum MapMarkerImageFactory {
  /// 장소와 길찾기 핀 이미지의 기본 한 변 길이(포인트)다.
  static let pinAssetSide: CGFloat = 44
  /// 이미지 높이에서 핀 끝이 놓이는 비율이다.
  static let pinTipRatio: CGFloat = 38.5 / MapMarkerImageFactory.pinAssetSide

  /// 메인 지도와 상세 지도에서 같은 장소 핀과 위치 기준점을 사용한다.
  ///
  /// - Parameters:
  ///   - pin: 장소 카테고리의 핀이다. 없으면 기본 핀을 사용한다.
  ///   - isSelected: 선택한 장소를 강조할지 여부다.
  /// - Returns: 표시할 이미지와 지도 좌표에 맞출 이미지 내부의 상대 위치다.
  static func placeMarker(
    pin: MapPlacePin?,
    isSelected: Bool
  ) -> (image: UIImage, anchor: CGPoint) {
    guard let pin, let asset = UIImage(named: pin.rawValue) else {
      /// 기본 핀에 적용할 선택 상태별 색상이다.
      let color = isSelected
        ? UIColor(red: 0.89, green: 0.35, blue: 0.20, alpha: 1)
        : UIColor(red: 0.29, green: 0.50, blue: 0.22, alpha: 1)
      return (self.pin(color: color, pointSize: isSelected ? 46 : 34), CGPoint(x: 0.5, y: 0.9))
    }

    /// 선택 상태에 따른 핀 한 변의 길이(포인트)다.
    let side = isSelected ? 54 : self.pinAssetSide
    /// 지도에 표시할 이미지 크기(포인트)다.
    let size = CGSize(width: side, height: side)
    /// 원본 비율을 유지해 그린 카테고리 핀이다.
    let image = UIGraphicsImageRenderer(size: size).image { _ in
      asset.draw(in: CGRect(origin: .zero, size: size))
    }
    return (image, CGPoint(x: 0.5, y: self.pinTipRatio))
  }

  /// 장소 마커로 쓰는 핀 이미지를 만든다.
  ///
  /// - Parameters:
  ///   - color: 입힐 색.
  ///   - pointSize: 심볼의 크기(포인트).
  /// - Returns: 지정한 색의 핀 이미지.
  static func pin(color: UIColor, pointSize: CGFloat) -> UIImage {
    return self.symbol("mappin.circle.fill", color: color, pointSize: pointSize)
  }

  /// 현재 위치를 나타내는 흰 테두리의 파란 점.
  static func currentLocationDot(diameter: CGFloat) -> UIImage {
    /// 점 이미지의 크기.
    let size = CGSize(width: diameter, height: diameter)
    return UIGraphicsImageRenderer(size: size).image { _ in
      /// 흰 테두리를 그릴 바깥 원의 영역.
      let outer = CGRect(origin: .zero, size: size)
      UIColor.white.setFill()
      UIBezierPath(ovalIn: outer).fill()
      UIColor.systemBlue.setFill()
      UIBezierPath(ovalIn: outer.insetBy(dx: diameter * 0.16, dy: diameter * 0.16)).fill()
    }
  }

  /// SF Symbol에 색을 고정해 입힌 이미지를 만든다.
  ///
  /// - Parameters:
  ///   - name: SF Symbol 이름.
  ///   - color: 입힐 색.
  ///   - pointSize: 심볼의 크기(포인트).
  /// - Returns: 색이 고정된 심볼 이미지.
  private static func symbol(_ name: String, color: UIColor, pointSize: CGFloat) -> UIImage {
    /// 심볼의 크기와 굵기 설정.
    let configuration = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
    /// 색을 입히기 전의 심볼 이미지.
    let image = UIImage(systemName: name, withConfiguration: configuration) ?? UIImage()
    // 지도 엔진은 다크 모드 색 변환 없이 이미지를 그리므로 색을 고정해 렌더링한다.
    return image.withTintColor(color, renderingMode: .alwaysOriginal)
  }
}
