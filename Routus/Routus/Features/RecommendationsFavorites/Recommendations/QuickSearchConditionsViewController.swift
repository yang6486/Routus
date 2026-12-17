import UIKit

/// 추천 조건 입력과 제출을 처리한다.
final class QuickSearchConditionsViewController: UIViewController {
  /// 남은 시간을 선택하는 컨트롤이다.
  @IBOutlet private weak var timeControl: UISegmentedControl!
  /// 예산 범위를 선택하는 컨트롤이다.
  @IBOutlet private weak var budgetControl: UISegmentedControl!
  /// 활동을 여러 개 선택할 수 있는 버튼들이다.
  @IBOutlet private var activityButtons: [UIButton]!
  /// 현재 조건으로 추천을 요청하는 버튼이다.
  @IBOutlet private weak var submitButton: UIButton!

  /// 현재 입력 중인 조건과 제출 여부를 관리한다.
  var viewModel = QuickSearchConditionsViewModel()
  /// 제출한 조건을 검색 흐름에 전달한다.
  var onSubmit: ((RecommendationCriteria) -> Void)?

  /// 입력 컨트롤을 구성하고 기존 조건을 표시한다.
  override func viewDidLoad() {
    super.viewDidLoad()
    /// 선택하지 않은 조건의 글자에 사용할 글꼴이다.
    let normalFont = RoutusTypography.font(size: 13, weight: .medium)
    /// 선택한 조건의 글자에 사용할 글꼴이다.
    let selectedFont = RoutusTypography.font(size: 13, weight: .semibold)
    for control in [self.timeControl, self.budgetControl].compactMap({ $0 }) {
      control.setTitleTextAttributes(
        [.foregroundColor: UIColor.routusText, .font: normalFont],
        for: .normal
      )
      control.setTitleTextAttributes(
        [.foregroundColor: UIColor.white, .font: selectedFont],
        for: .selected
      )
    }
    /// 추천 제출 버튼의 글래스 스타일 설정이다.
    var submit = UIButton.Configuration.prominentGlass()
    submit.title = "이 조건으로 추천받기"
    submit.baseBackgroundColor = .routusAccent
    self.submitButton.configuration = submit
    self.updateSelections()
  }

  /// 이전 지도 화면으로 취소할 수 있게 시스템 내비게이션 바를 표시한다.
  ///
  /// - Parameter animated: 전환에 애니메이션을 적용할지 여부.
  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    self.navigationController?.setNavigationBarHidden(false, animated: animated)
  }

  /// 선택한 시간 구간을 조건에 반영한다.
  ///
  /// - Parameter sender: 사용자 입력이 발생한 컨트롤.
  @IBAction private func timeDidChange(_ sender: UISegmentedControl) {
    self.viewModel.criteria.time = .init(rawValue: sender.selectedSegmentIndex)
  }

  /// 선택한 예산 구간을 조건에 반영한다.
  ///
  /// - Parameter sender: 사용자 입력이 발생한 컨트롤.
  @IBAction private func budgetDidChange(_ sender: UISegmentedControl) {
    self.viewModel.criteria.budget = .init(rawValue: sender.selectedSegmentIndex)
  }

  /// 누른 활동의 선택 여부를 전환한다.
  ///
  /// - Parameter sender: 사용자 입력이 발생한 컨트롤.
  @IBAction private func activityButtonDidTap(_ sender: UIButton) {
    guard let activity = RecommendationCriteria.Activity(rawValue: sender.tag) else { return }
    self.viewModel.toggleActivity(activity)
    self.updateSelections()
  }

  /// 중복 제출을 막고 입력 조건을 전달한다.
  ///
  /// - Parameter sender: 사용자 입력이 발생한 컨트롤.
  @IBAction private func submitButtonDidTap(_ sender: UIButton) {
    guard let onSubmit = self.onSubmit, let criteria = self.viewModel.submit() else { return }
    sender.isEnabled = false
    onSubmit(criteria)
  }

  /// 저장된 조건을 컨트롤과 접근성 상태에 반영한다.
  private func updateSelections() {
    self.timeControl.selectedSegmentIndex =
      self.viewModel.criteria.time?.rawValue ?? UISegmentedControl.noSegment
    self.budgetControl.selectedSegmentIndex =
      self.viewModel.criteria.budget?.rawValue ?? UISegmentedControl.noSegment
    self.submitButton.isEnabled = !self.viewModel.didSubmit && self.onSubmit != nil

    /// 선택된 활동에 표시할 흰색 체크 아이콘이다.
    let checkmark = UIImage(
      systemName: "checkmark",
      withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
    )?.withTintColor(.white, renderingMode: .alwaysOriginal)
    for button in self.activityButtons {
      guard let activity = RecommendationCriteria.Activity(rawValue: button.tag) else { continue }
      /// 해당 활동을 현재 조건에서 선택했는지 나타낸다.
      let isSelected = self.viewModel.criteria.activities.contains(activity)
      button.backgroundColor = isSelected ? .routusAccent : .routusPill
      button.setTitleColor(isSelected ? .white : .routusText, for: .normal)
      button.setImage(isSelected ? checkmark : nil, for: .normal)
      button.layer.cornerRadius = 16
      if isSelected {
        button.accessibilityTraits.insert(.selected)
      } else {
        button.accessibilityTraits.remove(.selected)
      }
    }
  }
}
