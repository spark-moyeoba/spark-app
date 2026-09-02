import Foundation
import SchedulingEngine
import SwiftUI
import UIKit

@MainActor
struct EventCreationFlowView: View {
  @Bindable var model: EventCreationModel
  let catalog: DemoCatalog
  let onCancel: () -> Void
  let onCreated: (Event) -> Void

  @State private var showsForm = true
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    NavigationStack {
      flowContent
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("취소", action: onCancel)
              .disabled(isBusy)
              .accessibilityIdentifier(model.accessibilityID("cancel"))
          }
        }
    }
    .environment(\.calendar, MoyeobaTime.seoulCalendar())
    .environment(\.timeZone, MoyeobaTime.seoulCalendar().timeZone)
    .interactiveDismissDisabled(isBusy)
    .overlay {
      if isBusy {
        ProgressView(progressText)
          .padding()
          .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
          .accessibilityIdentifier(model.accessibilityID("progress"))
      }
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active {
        model.refreshClockState()
        model.refreshAppleCalendarAuthorization()
      }
    }
    .onReceive(
      NotificationCenter.default.publisher(
        for: SystemAppleCalendarBusyProvider.storeChangedNotification
      )
    ) { _ in
      model.appleCalendarDidChange()
    }
  }

  @ViewBuilder
  private var flowContent: some View {
    if showsForm {
      EventCreationFormView(
        model: model,
        catalog: catalog,
        onResultsReady: { showsForm = false }
      )
    } else {
      switch model.phase {
      case .calendarFetchFailed:
        EventCreationCalendarFetchFailureView(
          model: model,
          onModify: { returnToForm() },
          onCompleted: onCreated
        )
      case .noCandidates(let reasons):
        EventCreationNoCandidatesView(
          model: model,
          reasons: reasons,
          onModify: {
            model.returnToEditing()
            showsForm = true
          },
          onCompleted: onCreated
        )
      case .recommendations, .saving, .failed, .created:
        EventCreationRecommendationsView(
          model: model,
          onModify: {
            returnToForm()
          },
          onCreated: onCreated
        )
      case .editing, .calculating:
        EventCreationFormView(
          model: model,
          catalog: catalog,
          onResultsReady: { showsForm = false }
        )
      }
    }
  }

  private var isBusy: Bool {
    switch model.phase {
    case .calculating, .saving:
      true
    default:
      false
    }
  }

  private var progressText: String {
    if model.phase == .saving {
      return model.isRescheduling ? "시간 변경 중" : "일정 저장 중"
    }
    return "가능한 시간 계산 중"
  }

  private func returnToForm() {
    guard model.phase != .saving, !model.isCreated else { return }
    model.returnToEditing()
    showsForm = true
  }
}

private struct EventSchedulingCard<Content: View>: View {
  @ViewBuilder let content: Content

  init(@ViewBuilder content: () -> Content) {
    self.content = content()
  }

  var body: some View {
    content
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(16)
      .background(
        Color(uiColor: .secondarySystemGroupedBackground),
        in: RoundedRectangle(cornerRadius: 16)
      )
      .overlay {
        RoundedRectangle(cornerRadius: 16)
          .stroke(Color.secondary.opacity(0.12), lineWidth: 1)
      }
  }
}

@MainActor
private struct EventCreationFormView: View {
  @Bindable var model: EventCreationModel
  let catalog: DemoCatalog
  let onResultsReady: () -> Void

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @FocusState private var isTitleFocused: Bool

  var body: some View {
    ScrollView {
      // 고정된 카드 몇 장뿐이라 lazy가 필요 없고, ScrollView 안의
      // LazyVStack은 하단 safeAreaInset과 콘텐츠 크기 재계산이 맞물려
      // 스크롤 직후 메인 스레드가 레이아웃 루프에 갇힌다.
      VStack(alignment: .leading, spacing: 16) {
        VStack(alignment: .leading, spacing: 6) {
          Text(model.isRescheduling ? "새 시간을 함께 찾아볼게요" : "약속 시간을 빠르게 정해 보세요")
            .font(.title2.bold())
          Text(
            model.isRescheduling
              ? "현재 참가자는 그대로 두고 선택한 기준에 맞는 새 시간을 찾아요."
              : "기본 정보와 만날 기한만 정하면 추천 시간을 바로 확인할 수 있어요."
          )
          .font(.subheadline)
          .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)

        EventSchedulingCard {
          if model.isRescheduling {
            VStack(alignment: .leading, spacing: 14) {
              schedulingSectionTitle("현재 모임", systemImage: "calendar")
              Text(model.draft.title)
                .font(.headline)
              Label(baselineIntervalText, systemImage: "clock")
                .font(.subheadline)
                .foregroundStyle(.secondary)
              Divider()
              Text("참가자")
                .font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
              ForEach(rescheduleParticipants) { user in
                LabeledContent(user.displayName, value: "참가자")
                  .accessibilityElement(children: .ignore)
                  .accessibilityLabel(user.displayName)
                  .accessibilityValue("참가자")
                  .accessibilityIdentifier(
                    model.accessibilityID(
                      "participants.\(user.id.uuidString.lowercased())"
                    )
                  )
              }
              Text(
                "현재 참여자만 조율 대상이며, 시간 변경 후에도 참여 상태는 바뀌지 않아요."
              )
              .font(.footnote)
              .foregroundStyle(.secondary)
            }
          } else {
            VStack(alignment: .leading, spacing: 14) {
              schedulingSectionTitle("일정 기본 정보", systemImage: "person.2")
              TextField("모임 이름", text: $model.draft.title)
                .textFieldStyle(.roundedBorder)
                .focused($isTitleFocused)
                .submitLabel(.done)
                .onSubmit { isTitleFocused = false }
                .accessibilityIdentifier("event.creation.title")

              VStack(alignment: .leading, spacing: 8) {
                Text("그룹")
                  .font(.subheadline.weight(.semibold))
                  .accessibilityHidden(true)
                Picker("그룹", selection: $model.draft.groupID) {
                  ForEach(catalog.groups) { group in
                    Text(group.name).tag(group.id)
                  }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .onChange(of: model.draft.groupID) { _, groupID in
                  selectGroup(groupID)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("그룹")
                .accessibilityValue(selectedGroupName)
                .accessibilityIdentifier("event.creation.group")
              }

              if case .failed(.input(.emptyTitle)) = model.phase {
                validationLabel("모임 이름을 입력해 주세요.")
              }

              Divider()
              Text("참가자")
                .font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
              ForEach(selectedGroupUsers) { user in
                participantControl(for: user)
              }
              Text("주최자는 항상 참가자에 포함돼요.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
          }
        }

        EventSchedulingCard {
          VStack(alignment: .leading, spacing: 12) {
            schedulingSectionTitle("추천 기준", systemImage: "person.2.badge.gearshape")
            Picker("추천 기준", selection: $model.draft.attendancePolicy) {
              ForEach(model.selectableAttendancePolicies, id: \.self) { policy in
                Text(EventCreationCopy.title(for: policy)).tag(policy)
              }
            }
            .pickerStyle(.menu)
            .accessibilityLabel("추천 기준")
            .accessibilityValue(
              EventCreationCopy.title(for: model.draft.attendancePolicy)
            )
            .accessibilityIdentifier(model.accessibilityID("attendance-policy"))
            Text(EventCreationCopy.description(for: model.draft.attendancePolicy))
              .font(.footnote)
              .foregroundStyle(.secondary)
            if !model.selectableAttendancePolicies.contains(.allOrganizers) {
              Text(
                "참가자에 운영진이 없어 '\(EventCreationCopy.title(for: AttendancePolicy.allOrganizers))' 기준은 선택할 수 없어요."
              )
              .font(.footnote)
              .foregroundStyle(.secondary)
            }
          }
        }

        EventSchedulingCard {
          VStack(alignment: .leading, spacing: 14) {
            schedulingSectionTitle("모임 길이", systemImage: "timer")
            Stepper(
              onIncrement: { changeDuration(by: 30) },
              onDecrement: { changeDuration(by: -30) }
            ) {
              Text(durationText)
                .font(.title3.weight(.semibold))
            }
            .accessibilityLabel("모임 길이")
            .accessibilityValue(durationText)
            .accessibilityIdentifier(model.accessibilityID("duration"))
          }
        }

        EventSchedulingCard {
          VStack(alignment: .leading, spacing: 14) {
            schedulingSectionTitle(
              "언제까지 만나야 하나요?",
              systemImage: "calendar.badge.clock"
            )
            Text("오늘을 첫날로 계산하고, 이미 지난 30분 구간은 제외해요.")
              .font(.footnote)
              .foregroundStyle(.secondary)

            LazyVGrid(
              columns: searchPresetColumns,
              spacing: 8
            ) {
              ForEach(EventSearchHorizonPreset.allCases, id: \.self) { preset in
                searchPresetButton(preset)
              }
            }
            .accessibilityIdentifier(model.accessibilityID("search-preset"))

            if model.draft.schedulingScope.preset == .custom {
              DatePicker(
                "마지막 날짜와 시간",
                selection: customLatestCandidateEndBinding,
                in: model.draft.schedulingScope
                  .searchStartDay...model.maximumCustomLatestCandidateEnd,
                displayedComponents: [.date, .hourAndMinute]
              )
              .accessibilityIdentifier(
                model.accessibilityID("search-custom-end")
              )
            }

            if model.isSearchStartDayStale {
              Button("오늘 기준으로 다시 맞추기") {
                model.continueWithToday()
              }
              .buttonStyle(.bordered)
              .accessibilityIdentifier(model.accessibilityID("search-continue"))
            }

            Divider()
            NavigationLink {
              EventCreationAvailabilityOverridesView(model: model)
            } label: {
              schedulingLinkLabel(
                "내 가능 시간 수정",
                detail: availabilityOverrideSummary,
                systemImage: "calendar.badge.checkmark"
              )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(
              model.accessibilityID("availability-overrides")
            )

            Divider()
            NavigationLink {
              EventCreationRangeOverridesView(model: model)
            } label: {
              schedulingLinkLabel(
                "날짜별 만남 시간 조정",
                detail: rangeOverrideSummary,
                systemImage: "slider.horizontal.3"
              )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(model.accessibilityID("range-overrides"))
          }
        }

        NavigationLink {
          EventCreationAdvancedSettingsView(
            model: model,
            onResultsReady: onResultsReady
          )
        } label: {
          EventSchedulingCard {
            schedulingLinkLabel(
              "세부 조건",
              detail: advancedSettingsSummary,
              systemImage: "gearshape"
            )
          }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(model.accessibilityID("advanced"))

        if let failure = formFailure {
          EventSchedulingCard {
            Label(
              EventCreationCopy.message(
                for: failure,
                isRescheduling: model.isRescheduling
              ),
              systemImage: "exclamationmark.circle.fill"
            )
            .foregroundStyle(.red)
            .accessibilityIdentifier(model.accessibilityID("validation"))
          }
        }
      }
      .padding(16)
      .padding(.bottom, 8)
    }
    .background(Color(uiColor: .systemGroupedBackground))
    .scrollDismissesKeyboard(.interactively)
    .navigationTitle(model.isRescheduling ? "시간 다시 정하기" : "일정 만들기")
    .navigationBarTitleDisplayMode(.inline)
    .accessibilityIdentifier(model.accessibilityID("form"))
    .safeAreaInset(edge: .bottom) {
      Button {
        findCandidates()
      } label: {
        Label("가능한 시간 찾기", systemImage: "sparkles")
          .font(.headline)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 4)
      }
      .buttonStyle(.borderedProminent)
      .controlSize(.large)
      .disabled(model.isRequestingAppleCalendarAccess)
      .accessibilityIdentifier(model.accessibilityID("find"))
      .padding(.horizontal, 16)
      .padding(.vertical, 10)
      .background(.bar)
    }
  }

  private func schedulingSectionTitle(
    _ title: String,
    systemImage: String
  ) -> some View {
    Label(title, systemImage: systemImage)
      .font(.headline)
      .accessibilityAddTraits(.isHeader)
  }

  private func searchPresetButton(
    _ preset: EventSearchHorizonPreset
  ) -> some View {
    let isSelected = model.draft.schedulingScope.preset == preset
    return Button {
      model.applySearchPreset(preset)
    } label: {
      HStack(spacing: 6) {
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
          .accessibilityHidden(true)
        Text(EventCreationCopy.title(for: preset))
          .font(.subheadline.weight(.semibold))
          .multilineTextAlignment(.center)
          .lineLimit(2)
      }
      .frame(maxWidth: .infinity, minHeight: 44)
      .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
      .background(
        isSelected ? Color.accentColor.opacity(0.12) : Color.clear,
        in: RoundedRectangle(cornerRadius: 10)
      )
      .overlay {
        RoundedRectangle(cornerRadius: 10)
          .stroke(
            isSelected ? Color.accentColor : Color.secondary.opacity(0.25),
            lineWidth: isSelected ? 2 : 1
          )
      }
    }
    .buttonStyle(.plain)
    .accessibilityLabel(EventCreationCopy.title(for: preset))
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .accessibilityIdentifier(
      model.accessibilityID("search-preset.\(preset.rawValue)")
    )
  }

  private var searchPresetColumns: [GridItem] {
    if dynamicTypeSize.isAccessibilitySize {
      return [GridItem(.flexible())]
    }
    return [GridItem(.flexible()), GridItem(.flexible())]
  }

  private func schedulingLinkLabel(
    _ title: String,
    detail: String,
    systemImage: String
  ) -> some View {
    HStack(spacing: 12) {
      Image(systemName: systemImage)
        .font(.title3)
        .foregroundStyle(.tint)
        .frame(width: 28)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
          .font(.body.weight(.semibold))
          .foregroundStyle(.primary)
        Text(detail)
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
      Spacer(minLength: 8)
      Image(systemName: "chevron.right")
        .font(.footnote.weight(.semibold))
        .foregroundStyle(.tertiary)
        .accessibilityHidden(true)
    }
    .contentShape(Rectangle())
  }

  private var availabilityOverrideSummary: String {
    let count = model.draft.schedulingScope.availabilityOverrides.count
    return count == 0 ? "내 일정 기준으로 자동 계산" : "직접 바꾼 시간 \(count)칸"
  }

  private var rangeOverrideSummary: String {
    let count = model.draft.schedulingScope.rangeOverrides.count
    return count == 0 ? "기본 09:00–18:00" : "직접 조정한 날짜 \(count)일"
  }

  private var advancedSettingsSummary: String {
    var details: [String] = []
    if !model.isRescheduling {
      if let capacity = model.draft.capacity {
        details.append("정원 \(capacity)명")
      } else {
        details.append("정원 없음")
      }
    }
    if !model.draft.avoidancePresets.isEmpty {
      details.append("피하고 싶은 시간 \(model.draft.avoidancePresets.count)개")
    }
    if model.draft.timeOrdering != .standard {
      details.append(EventCreationCopy.title(for: model.draft.timeOrdering))
    }
    if model.includesAppleCalendar {
      details.append("Apple Calendar 반영")
    }
    return details.isEmpty ? "정원, 시간 선호, Calendar" : details.joined(separator: " · ")
  }

  @ViewBuilder
  private func participantControl(for user: UserProfile) -> some View {
    if user.id == catalog.currentUser.id {
      LabeledContent(user.displayName, value: "주최자 · 참가자")
        .accessibilityIdentifier(
          "event.creation.participants.\(user.id.uuidString.lowercased())"
        )
    } else {
      Toggle(
        user.displayName,
        isOn: participantSelectionBinding(for: user.id)
      )
      .accessibilityIdentifier(
        "event.creation.participants.\(user.id.uuidString.lowercased())"
      )
    }
  }

  private var selectedGroupUsers: [UserProfile] {
    guard
      let group = catalog.groups.first(where: {
        $0.id == model.draft.groupID
      })
    else {
      return []
    }
    return group.memberIDs.compactMap(catalog.user(withID:))
  }

  private var selectedGroupName: String {
    catalog.groups.first(where: { $0.id == model.draft.groupID })?.name
      ?? "선택되지 않음"
  }

  private var rescheduleParticipants: [UserProfile] {
    model.draft.participantIDs.compactMap(catalog.user(withID:))
  }

  private var baselineIntervalText: String {
    guard let event = model.baselineEvent else { return "-" }
    return MoyeobaDateText.interval(start: event.start, end: event.end)
  }

  private var durationText: String {
    let hours = model.draft.durationMinutes / 60
    let minutes = model.draft.durationMinutes % 60
    if hours == 0 { return "\(minutes)분" }
    if minutes == 0 { return "\(hours)시간" }
    return "\(hours)시간 \(minutes)분"
  }

  private var formFailure: EventCreationFailure? {
    guard case .failed(let failure) = model.phase else { return nil }
    return failure
  }

  private func selectGroup(_ groupID: UUID) {
    guard let group = catalog.groups.first(where: { $0.id == groupID }) else {
      return
    }
    var draft = model.draft
    draft.participantIDs = group.memberIDs
    draft.capacity = nil
    model.draft = draft
  }

  private func participantSelectionBinding(
    for participantID: UUID
  ) -> Binding<Bool> {
    Binding(
      get: { model.draft.participantIDs.contains(participantID) },
      set: { isSelected in
        var draft = model.draft
        var participantIDs = Set(draft.participantIDs)
        if isSelected {
          participantIDs.insert(participantID)
        } else {
          participantIDs.remove(participantID)
        }
        if let group = catalog.groups.first(where: {
          $0.id == draft.groupID
        }) {
          draft.participantIDs = group.memberIDs.filter {
            participantIDs.contains($0)
          }
        }
        model.draft = draft
      }
    )
  }

  private var customLatestCandidateEndBinding: Binding<Date> {
    Binding(
      get: { model.draft.schedulingScope.latestCandidateEnd },
      set: { model.setCustomLatestCandidateEnd($0) }
    )
  }

  private func changeDuration(by amount: Int) {
    var draft = model.draft
    draft.durationMinutes = max(30, draft.durationMinutes + amount)
    model.draft = draft
  }

  private func findCandidates() {
    Task {
      await model.findCandidates()
      switch model.phase {
      case .calendarFetchFailed, .recommendations, .noCandidates:
        isTitleFocused = false
        onResultsReady()
      case .failed(let failure):
        if failure == .input(.emptyTitle) {
          isTitleFocused = true
        }
        UIAccessibility.post(
          notification: .announcement,
          argument: EventCreationCopy.message(
            for: failure,
            isRescheduling: model.isRescheduling
          )
        )
      default:
        break
      }
    }
  }

  private func validationLabel(_ message: String) -> some View {
    Label(message, systemImage: "exclamationmark.circle.fill")
      .foregroundStyle(.red)
      .accessibilityIdentifier("event.creation.validation.title")
  }
}

@MainActor
private struct EventCreationAdvancedSettingsView: View {
  @Bindable var model: EventCreationModel
  let onResultsReady: () -> Void

  var body: some View {
    Form {
      if !model.isRescheduling {
        Section {
          Toggle("정원 설정", isOn: capacityEnabledBinding)
            .accessibilityIdentifier("event.creation.capacity.enabled")

          if let capacity = model.draft.capacity {
            Stepper(
              onIncrement: { changeCapacity(by: 1) },
              onDecrement: { changeCapacity(by: -1) }
            ) {
              LabeledContent("정원", value: "\(capacity)명")
            }
            .accessibilityIdentifier("event.creation.capacity")
          }
        } header: {
          Text("참여 정원")
        } footer: {
          Text("정원을 끄면 인원 제한 없이 참여할 수 있어요.")
        }
      }

      Section {
        ForEach(EventAvoidancePreset.allCases, id: \.self) { preset in
          Toggle(
            EventCreationCopy.title(for: preset),
            isOn: avoidanceBinding(preset)
          )
          .accessibilityIdentifier(
            model.accessibilityID("avoidance.\(preset.rawValue)")
          )
        }
      } header: {
        Text("피하고 싶은 시간")
      } footer: {
        Text("가능한 시간을 없애지 않고, 같은 조건이면 선택한 시간대를 뒤로 미뤄요.")
      }

      Section("시간대 선호") {
        Picker("우선 시간", selection: $model.draft.timeOrdering) {
          ForEach(EventTimeOrdering.allCases, id: \.self) { ordering in
            Text(EventCreationCopy.title(for: ordering)).tag(ordering)
          }
        }
        .pickerStyle(.navigationLink)
        .accessibilityIdentifier(model.accessibilityID("ordering"))
      }

      Section {
        Toggle(
          "Apple Calendar 반영",
          isOn: Binding(
            get: { model.includesAppleCalendar },
            set: { isIncluded in
              Task { @MainActor [model] in
                await model.setAppleCalendarIncluded(isIncluded)
              }
            }
          )
        )
        .disabled(model.isRequestingAppleCalendarAccess)
        .accessibilityIdentifier(model.accessibilityID("calendar.toggle"))

        appleCalendarStatus
      } header: {
        Text("내 Calendar 일정")
      } footer: {
        if model.isRescheduling && model.includesAppleCalendar {
          Text(
            "Calendar 복사본 때문에 현재 일정 주변 후보가 제외될 수 있어요. "
              + "새 시간으로 변경해도 기존 복사본은 자동 변경되지 않아요."
          )
        } else {
          Text("제목·장소 같은 세부정보는 사용하거나 저장하지 않아요.")
        }
      }
    }
    .navigationTitle("세부 조건")
    .navigationBarTitleDisplayMode(.inline)
    .accessibilityIdentifier(model.accessibilityID("advanced.form"))
  }

  @ViewBuilder
  private var appleCalendarStatus: some View {
    switch model.appleCalendarSourceState {
    case .notIncluded:
      Label("수동 일정만 반영", systemImage: "calendar.badge.minus")
        .foregroundStyle(.secondary)
        .accessibilityIdentifier(model.accessibilityID("calendar.status"))
    case .requestingAccess:
      HStack {
        ProgressView()
        Text("Calendar 읽기 권한 확인 중")
      }
      .accessibilityIdentifier(model.accessibilityID("calendar.status"))
    case .ready:
      Label("다음 계산에 Calendar 반영", systemImage: "calendar")
        .foregroundStyle(.secondary)
        .accessibilityIdentifier(model.accessibilityID("calendar.status"))
    case .fetching:
      Label("Calendar 불러오는 중", systemImage: "calendar")
        .foregroundStyle(.secondary)
        .accessibilityIdentifier(model.accessibilityID("calendar.status"))
    case .included:
      Label("Calendar가 반영된 상태", systemImage: "calendar.badge.checkmark")
        .foregroundStyle(.secondary)
        .accessibilityIdentifier(model.accessibilityID("calendar.status"))
    case .unavailable(let authorization):
      Label(
        calendarUnavailableMessage(for: authorization),
        systemImage: "calendar.badge.exclamationmark"
      )
      .foregroundStyle(.orange)
      .accessibilityIdentifier(model.accessibilityID("calendar.status"))

      if authorization != .notDetermined {
        Button("설정 열기") {
          guard let url = URL(string: UIApplication.openSettingsURLString)
          else { return }
          UIApplication.shared.open(url)
        }
        .accessibilityIdentifier(model.accessibilityID("calendar.settings"))
      }
    case .fetchFailed(let usingManualFallback):
      Label(
        usingManualFallback
          ? "불러오지 못해 수동 일정만 반영 중"
          : "Calendar를 다시 불러와야 해요.",
        systemImage: "exclamationmark.triangle"
      )
      .foregroundStyle(.orange)
      .accessibilityIdentifier(model.accessibilityID("calendar.error"))

      Button("다시 시도") {
        retryAppleCalendarFetch()
      }
      .accessibilityIdentifier(model.accessibilityID("calendar.retry"))

      if !usingManualFallback {
        Button("수동 일정만으로 계속") {
          continueWithoutAppleCalendar()
        }
        .accessibilityIdentifier(model.accessibilityID("calendar.fallback"))
      }
    }
  }

  private func retryAppleCalendarFetch() {
    Task {
      await model.retryAppleCalendarFetch()
      finishCalendarRecoveryIfNeeded()
    }
  }

  private func continueWithoutAppleCalendar() {
    Task {
      await model.continueWithoutAppleCalendarAfterFetchFailure()
      finishCalendarRecoveryIfNeeded()
    }
  }

  private func finishCalendarRecoveryIfNeeded() {
    switch model.phase {
    case .recommendations, .noCandidates:
      onResultsReady()
    default:
      break
    }
  }

  private func calendarUnavailableMessage(
    for authorization: AppleCalendarAuthorization
  ) -> String {
    switch authorization {
    case .notDetermined:
      "Apple Calendar 미포함"
    case .denied:
      "Calendar 읽기 권한이 거부되었어요."
    case .restricted:
      "Calendar 접근이 제한되었어요."
    case .writeOnly:
      "Calendar 읽기 권한이 없어요."
    case .fullAccess:
      "Apple Calendar를 다시 확인해 주세요."
    }
  }

  private func avoidanceBinding(
    _ preset: EventAvoidancePreset
  ) -> Binding<Bool> {
    Binding(
      get: { model.draft.avoidancePresets.contains(preset) },
      set: { isSelected in
        var draft = model.draft
        if isSelected {
          draft.avoidancePresets.insert(preset)
        } else {
          draft.avoidancePresets.remove(preset)
        }
        model.draft = draft
      }
    )
  }

  private func changeCapacity(by amount: Int) {
    var draft = model.draft
    draft.capacity = max(1, (draft.capacity ?? 1) + amount)
    model.draft = draft
  }

  private var capacityEnabledBinding: Binding<Bool> {
    Binding(
      get: { model.draft.capacity != nil },
      set: { isEnabled in
        var draft = model.draft
        draft.capacity =
          isEnabled
          ? max(1, draft.participantIDs.count)
          : nil
        model.draft = draft
      }
    )
  }

}

@MainActor
private struct EventCreationRangeOverridesView: View {
  @Bindable var model: EventCreationModel

  var body: some View {
    List(model.searchHorizonDays, id: \.self) { day in
      NavigationLink {
        EventCreationDayRangeOverrideView(model: model, day: day)
      } label: {
        LabeledContent {
          Text(rangeSummary(for: day))
            .foregroundStyle(.secondary)
        } label: {
          Text(day, format: .dateTime.month().day().weekday())
        }
      }
      .accessibilityIdentifier(
        model.accessibilityID(
          "range-day.\(Int(day.timeIntervalSince1970))"
        )
      )
    }
    .navigationTitle("날짜별 시간 조정")
    .navigationBarTitleDisplayMode(.inline)
    .overlay {
      if model.searchHorizonDays.isEmpty {
        ContentUnavailableView(
          "조정할 날짜가 없어요",
          systemImage: "calendar.badge.exclamationmark"
        )
      }
    }
  }

  private func rangeSummary(for day: Date) -> String {
    guard let override = model.rangeOverride(on: day) else {
      return "기본 09:00–18:00"
    }
    guard !override.ranges.isEmpty else { return "제외" }
    return "직접 설정 \(override.ranges.count)개"
  }
}

@MainActor
private struct EventCreationDayRangeOverrideView: View {
  @Bindable var model: EventCreationModel
  let day: Date

  var body: some View {
    Form {
      Section {
        Toggle("이 날짜 제외", isOn: excludedBinding)
          .accessibilityIdentifier(model.accessibilityID("range-day.excluded"))
      }

      if !isExcluded {
        Section {
          if let override = model.rangeOverride(on: day) {
            ForEach(Array(override.ranges.enumerated()), id: \.element.id) {
              index,
              range in
              DatePicker(
                "시작 \(index + 1)",
                selection: rangeBinding(id: range.id, keyPath: \.start),
                in: day...endOfDay,
                displayedComponents: .hourAndMinute
              )
              DatePicker(
                "종료 \(index + 1)",
                selection: rangeBinding(id: range.id, keyPath: \.end),
                in: day...endOfDay,
                displayedComponents: .hourAndMinute
              )
              Button("시간 범위 \(index + 1) 삭제", role: .destructive) {
                removeRange(id: range.id)
              }
            }

            Button {
              addRange()
            } label: {
              Label("나뉜 시간 범위 추가", systemImage: "plus")
            }
          } else {
            LabeledContent("현재 범위", value: "09:00–18:00")
            Button("시간 직접 조정") {
              model.setRangeOverride([defaultRange], on: day)
            }
          }
        } header: {
          Text("시간 범위")
        } footer: {
          Text("30분 경계에 맞추세요. 겹치거나 맞닿은 범위는 자동으로 합쳐져요.")
        }
      }

      if model.rangeOverride(on: day) != nil {
        Section {
          Button("기본 09:00–18:00으로 되돌리기") {
            model.setRangeOverride(nil, on: day)
          }
        }
      }
    }
    .navigationTitle(day.formatted(.dateTime.month().day().weekday()))
    .navigationBarTitleDisplayMode(.inline)
  }

  private var isExcluded: Bool {
    model.rangeOverride(on: day)?.ranges.isEmpty == true
  }

  private var excludedBinding: Binding<Bool> {
    Binding(
      get: { isExcluded },
      set: { excluded in
        model.setRangeOverride(excluded ? [] : nil, on: day)
      }
    )
  }

  private var defaultRange: EventCandidateRangeDraft {
    let calendar = MoyeobaTime.seoulCalendar()
    return EventCandidateRangeDraft(
      id: UUID(),
      start: calendar.date(
        bySettingHour: 9,
        minute: 0,
        second: 0,
        of: day
      )!,
      end: calendar.date(
        bySettingHour: 18,
        minute: 0,
        second: 0,
        of: day
      )!
    )
  }

  private var endOfDay: Date {
    let calendar = MoyeobaTime.seoulCalendar()
    return calendar.date(byAdding: .day, value: 1, to: day)!
      .addingTimeInterval(-1)
  }

  private func rangeBinding(
    id: UUID,
    keyPath: WritableKeyPath<EventCandidateRangeDraft, Date>
  ) -> Binding<Date> {
    Binding(
      get: {
        model.rangeOverride(on: day)?.ranges.first(where: { $0.id == id })?[
          keyPath: keyPath
        ] ?? day
      },
      set: { date in
        guard var ranges = model.rangeOverride(on: day)?.ranges,
          let index = ranges.firstIndex(where: { $0.id == id })
        else { return }
        ranges[index][keyPath: keyPath] = date
        model.setRangeOverride(ranges, on: day)
      }
    )
  }

  private func addRange() {
    let calendar = MoyeobaTime.seoulCalendar()
    guard
      let start = calendar.date(
        bySettingHour: 18,
        minute: 30,
        second: 0,
        of: day
      ),
      let end = calendar.date(
        bySettingHour: 19,
        minute: 30,
        second: 0,
        of: day
      )
    else { return }
    var ranges = model.rangeOverride(on: day)?.ranges ?? []
    ranges.append(EventCandidateRangeDraft(id: UUID(), start: start, end: end))
    model.setRangeOverride(ranges, on: day)
  }

  private func removeRange(id: UUID) {
    guard var ranges = model.rangeOverride(on: day)?.ranges else { return }
    ranges.removeAll { $0.id == id }
    model.setRangeOverride(ranges, on: day)
  }
}

@MainActor
private struct EventCreationAvailabilityOverridesView: View {
  @Bindable var model: EventCreationModel
  @State private var selectedDay: Date?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        VStack(alignment: .leading, spacing: 6) {
          Text("내가 가능한 시간을 빠르게 표시하세요")
            .font(.title3.bold())
          Text("시간을 탭하면 자동 → 가능 → 불가능 순서로 바뀌고 바로 반영돼요.")
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }

        if !availableDays.isEmpty {
          ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
              ForEach(availableDays, id: \.self) { day in
                dayButton(day)
              }
            }
            .padding(.vertical, 2)
          }

          EventSchedulingCard {
            VStack(spacing: 8) {
              ForEach(selectedDayCells, id: \.self) { cellStart in
                EventAvailabilityTimelineCell(
                  cellStart: cellStart,
                  status: model.availabilityOverrideStatus(at: cellStart),
                  accessibilityIdentifier: model.accessibilityID(
                    "availability.\(Int(cellStart.timeIntervalSince1970))"
                  )
                ) {
                  advanceStatus(at: cellStart)
                }
              }
            }
          }
        } else {
          ContentUnavailableView(
            "수정할 시간이 없어요",
            systemImage: "calendar.badge.exclamationmark",
            description: Text("만날 기한이나 날짜별 시간을 먼저 확인해 주세요.")
          )
        }

        availabilityLegend
      }
      .padding(16)
    }
    .background(Color(uiColor: .systemGroupedBackground))
    .navigationTitle("내 가능 시간 수정")
    .navigationBarTitleDisplayMode(.inline)
    .onAppear { selectFirstDayIfNeeded() }
    .onChange(of: availableDays) { _, _ in selectFirstDayIfNeeded() }
  }

  private var availableDays: [Date] {
    let calendar = MoyeobaTime.seoulCalendar()
    return Array(
      Set(model.availabilityOverrideCellStarts.map(calendar.startOfDay(for:)))
    ).sorted()
  }

  private var selectedDayCells: [Date] {
    guard let selectedDay else { return [] }
    let calendar = MoyeobaTime.seoulCalendar()
    return model.availabilityOverrideCellStarts.filter {
      calendar.isDate($0, inSameDayAs: selectedDay)
    }
  }

  private func dayButton(_ day: Date) -> some View {
    let isSelected = selectedDay == day
    return Button {
      selectedDay = day
    } label: {
      VStack(spacing: 2) {
        Text(day, format: .dateTime.weekday(.abbreviated))
          .font(.caption)
        Text(day, format: .dateTime.month().day())
          .font(.subheadline.weight(.semibold))
      }
      .frame(minWidth: 70, minHeight: 48)
      .foregroundStyle(isSelected ? Color.white : Color.primary)
      .background(
        isSelected ? Color.accentColor : Color(uiColor: .secondarySystemGroupedBackground),
        in: RoundedRectangle(cornerRadius: 12)
      )
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .accessibilityIdentifier(
      model.accessibilityID(
        "availability-day.\(Int(day.timeIntervalSince1970))"
      )
    )
  }

  private var availabilityLegend: some View {
    EventSchedulingCard {
      VStack(alignment: .leading, spacing: 10) {
        Text("표시 안내")
          .font(.subheadline.weight(.semibold))
        ForEach(EventAvailabilityOverrideStatus.allCases, id: \.self) { status in
          Label(status.timelineTitle, systemImage: status.timelineSymbol)
            .font(.footnote)
            .foregroundStyle(status.timelineTint)
        }
        Text("자동은 내 일정과 선택한 Calendar를 따르고, 직접 표시한 상태만 덮어써요.")
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
    }
  }

  private func selectFirstDayIfNeeded() {
    if let selectedDay, availableDays.contains(selectedDay) { return }
    selectedDay = availableDays.first
  }

  private func advanceStatus(at cellStart: Date) {
    let nextStatus: EventAvailabilityOverrideStatus
    switch model.availabilityOverrideStatus(at: cellStart) {
    case .automatic:
      nextStatus = .available
    case .available:
      nextStatus = .unavailable
    case .unavailable:
      nextStatus = .automatic
    }
    model.setAvailabilityOverride(nextStatus, at: cellStart)
  }
}

private struct EventAvailabilityTimelineCell: View {
  let cellStart: Date
  let status: EventAvailabilityOverrideStatus
  let accessibilityIdentifier: String
  let advance: () -> Void

  var body: some View {
    Button(action: advance) {
      HStack(spacing: 12) {
        Text(cellStart, format: .dateTime.hour().minute())
          .font(.body.monospacedDigit().weight(.semibold))
          .frame(minWidth: 58, alignment: .leading)

        Rectangle()
          .fill(status.timelineTint.opacity(0.55))
          .frame(width: 3, height: 34)
          .clipShape(Capsule())
          .accessibilityHidden(true)

        Image(systemName: status.timelineSymbol)
          .font(.title3)
          .foregroundStyle(status.timelineTint)
          .frame(width: 24)
          .accessibilityHidden(true)

        VStack(alignment: .leading, spacing: 2) {
          Text(status.timelineTitle)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
          Text(status.timelineDetail)
            .font(.caption)
            .foregroundStyle(.secondary)
        }

        Spacer(minLength: 0)
      }
      .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
      .padding(.horizontal, 12)
      .background(
        status.timelineTint.opacity(status == .automatic ? 0.04 : 0.1),
        in: RoundedRectangle(cornerRadius: 12)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      cellStart.formatted(.dateTime.hour().minute())
    )
    .accessibilityValue(status.timelineTitle)
    .accessibilityHint("탭하면 다음 상태로 바뀝니다.")
    .accessibilityIdentifier(accessibilityIdentifier)
  }
}

extension EventAvailabilityOverrideStatus {
  fileprivate var timelineTitle: String {
    switch self {
    case .automatic:
      "일정 자동 반영"
    case .available:
      "직접 가능"
    case .unavailable:
      "직접 불가능"
    }
  }

  fileprivate var timelineDetail: String {
    switch self {
    case .automatic:
      "내 일정과 선택한 Calendar 기준"
    case .available:
      "자동 일정 판단보다 우선"
    case .unavailable:
      "이 시간은 추천에서 제외"
    }
  }

  fileprivate var timelineSymbol: String {
    switch self {
    case .automatic:
      "circle.dotted"
    case .available:
      "checkmark.circle.fill"
    case .unavailable:
      "xmark.circle.fill"
    }
  }

  fileprivate var timelineTint: Color {
    switch self {
    case .automatic:
      .secondary
    case .available:
      .green
    case .unavailable:
      .red
    }
  }
}

@MainActor
private struct EventCreationCalendarFetchFailureView: View {
  @Bindable var model: EventCreationModel
  let onModify: () -> Void
  let onCompleted: (Event) -> Void

  var body: some View {
    List {
      if let baselineEvent = model.baselineEvent {
        Section("현재 일정") {
          Button {
            model.selectBaseline()
          } label: {
            Label(
              MoyeobaDateText.interval(
                start: baselineEvent.start,
                end: baselineEvent.end
              ),
              systemImage: model.isBaselineSelected
                ? "checkmark.circle.fill" : "calendar"
            )
          }
          .accessibilityIdentifier("event.reschedule.baseline")

          if model.isBaselineSelected {
            Button("현재 일정 유지") {
              Task {
                if let event = await model.saveSelectedEvent() {
                  onCompleted(event)
                }
              }
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("event.reschedule.confirm")
          }
        }
      }

      Section("Apple Calendar") {
        Label(
          "Apple Calendar를 불러오지 못해 추천을 아직 계산하지 않았어요.",
          systemImage: "exclamationmark.triangle.fill"
        )
        .foregroundStyle(.orange)
        .accessibilityIdentifier(model.accessibilityID("calendar.error"))

        Button("다시 시도") {
          Task { await model.retryAppleCalendarFetch() }
        }
        .accessibilityIdentifier(model.accessibilityID("calendar.retry"))

        Button("수동 일정만으로 계속") {
          Task {
            await model.continueWithoutAppleCalendarAfterFetchFailure()
          }
        }
        .accessibilityIdentifier(model.accessibilityID("calendar.fallback"))
      }

      Section {
        Button("조건 수정", action: onModify)
          .accessibilityIdentifier(model.accessibilityID("modify"))
      }
    }
    .navigationTitle("Calendar 확인 필요")
    .navigationBarTitleDisplayMode(.inline)
    .accessibilityIdentifier(model.accessibilityID("calendar.failure"))
  }
}

@MainActor
private struct AppleCalendarManualFallbackNotice: View {
  @Bindable var model: EventCreationModel

  var body: some View {
    if model.appleCalendarSourceState
      == .fetchFailed(usingManualFallback: true)
    {
      EventSchedulingCard {
        VStack(alignment: .leading, spacing: 10) {
          Label(
            "Calendar를 불러오지 못해 수동 일정만 반영한 결과예요.",
            systemImage: "exclamationmark.triangle"
          )
          .foregroundStyle(.orange)
          .accessibilityIdentifier(model.accessibilityID("calendar.error"))

          Button("Apple Calendar 다시 시도") {
            Task { await model.retryAppleCalendarFetch() }
          }
          .buttonStyle(.bordered)
          .accessibilityIdentifier(model.accessibilityID("calendar.retry"))
        }
      }
    }
  }
}

@MainActor
private struct EventCreationRecommendationsView: View {
  @Bindable var model: EventCreationModel
  let onModify: () -> Void
  let onCreated: (Event) -> Void

  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 14) {
        VStack(alignment: .leading, spacing: 5) {
          Text("추천 시간")
            .font(.title2.bold())
          Text("참석 가능한 인원과 선택한 선호를 함께 비교했어요.")
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)

        if let baselineEvent = model.baselineEvent {
          Button {
            model.selectBaseline()
          } label: {
            EventSchedulingCard {
              HStack(spacing: 12) {
                Image(systemName: "calendar")
                  .font(.title3)
                  .foregroundStyle(.tint)
                  .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                  Text("현재 일정 유지")
                    .font(.headline)
                    .foregroundStyle(.primary)
                  Text(
                    MoyeobaDateText.interval(
                      start: baselineEvent.start,
                      end: baselineEvent.end
                    )
                  )
                  .font(.subheadline)
                  .foregroundStyle(.secondary)
                }
                Spacer()
                Image(
                  systemName: model.isBaselineSelected
                    ? "checkmark.circle.fill" : "circle"
                )
                .foregroundStyle(
                  model.isBaselineSelected ? Color.accentColor : Color.secondary
                )
                .accessibilityHidden(true)
              }
            }
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(
            model.isBaselineSelected ? .isSelected : []
          )
          .accessibilityIdentifier("event.reschedule.baseline")
        }

        AppleCalendarManualFallbackNotice(model: model)

        ForEach(
          Array(model.topCandidates.enumerated()),
          id: \.element.candidate.interval
        ) { index, candidate in
          candidateRow(candidate, badgeTitle: "추천 \(index + 1)순위")
        }

        if let selectedOutsideTopCandidates {
          VStack(alignment: .leading, spacing: 8) {
            Text("다른 시간에서 선택")
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(.secondary)
            candidateRow(selectedOutsideTopCandidates, badgeTitle: "선택한 시간")
          }
        }

        NavigationLink {
          EventCreationAllCandidatesView(model: model)
        } label: {
          EventSchedulingCard {
            HStack(spacing: 12) {
              Image(systemName: "timeline.selection")
                .font(.title3)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
              VStack(alignment: .leading, spacing: 2) {
                Text("다른 시간 보기")
                  .font(.body.weight(.semibold))
                  .foregroundStyle(.primary)
                Text("날짜별 \(model.timelineEvaluations.count)개 시간 비교")
                  .font(.footnote)
                  .foregroundStyle(.secondary)
              }
              Spacer()
              Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            }
          }
        }
        .buttonStyle(.plain)
        .disabled(
          model.timelineEvaluations.isEmpty || model.phase != .recommendations
        )
        .accessibilityIdentifier(model.accessibilityID("show-all"))

        if let failure {
          EventSchedulingCard {
            Label(
              EventCreationCopy.message(
                for: failure,
                isRescheduling: model.isRescheduling
              ),
              systemImage: "exclamationmark.triangle.fill"
            )
            .foregroundStyle(.red)
            .accessibilityIdentifier(model.accessibilityID("error"))
          }
        }

        Button("조건 수정", action: onModify)
          .font(.body.weight(.semibold))
          .frame(maxWidth: .infinity)
          .disabled(model.phase == .saving || model.isCreated)
          .accessibilityIdentifier(model.accessibilityID("modify"))
      }
      .padding(16)
      .padding(.bottom, 8)
    }
    .background(Color(uiColor: .systemGroupedBackground))
    .navigationTitle("추천 시간")
    .navigationBarTitleDisplayMode(.inline)
    .accessibilityIdentifier(model.accessibilityID("recommendations"))
    .safeAreaInset(edge: .bottom) {
      VStack(spacing: 8) {
        if showsRescheduleResetNotice {
          Text("시간을 변경해도 참여자는 유지되고 대기 명단은 비워져요.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier(
              model.accessibilityID("reset-notice")
            )
        }

        Button {
          createEvent()
        } label: {
          Label(confirmTitle, systemImage: "checkmark.circle.fill")
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(!canConfirm)
        .accessibilityIdentifier(model.accessibilityID("confirm"))
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 10)
      .background(.bar)
    }
    .onAppear { model.recommendationScreenDidAppear() }
    .onDisappear { model.recommendationScreenDidDisappear() }
  }

  private var failure: EventCreationFailure? {
    guard case .failed(let failure) = model.phase else { return nil }
    return failure
  }

  private var canConfirm: Bool {
    guard model.selectedCandidate != nil || model.isBaselineSelected else {
      return false
    }
    switch model.phase {
    case .recommendations, .noCandidates, .failed(.creationUnavailable):
      return true
    default:
      return false
    }
  }

  // 새 시간 확정만 attendance/waitlist를 초기화하므로 baseline 유지에는
  // 표시하지 않는다.
  private var showsRescheduleResetNotice: Bool {
    model.isRescheduling && model.selectedCandidate != nil
      && !model.isBaselineSelected
  }

  private var confirmTitle: String {
    if model.phase == .failed(.creationUnavailable) {
      return model.isRescheduling ? "다시 변경" : "다시 저장"
    }
    if model.isBaselineSelected {
      return "현재 일정 유지"
    }
    return model.isRescheduling ? "이 시간으로 변경" : "이 시간으로 일정 확정"
  }

  private var selectedOutsideTopCandidates: RankedCandidate? {
    guard let selectedCandidate = model.selectedCandidate,
      !model.topCandidates.contains(selectedCandidate)
    else { return nil }
    return selectedCandidate
  }

  private func candidateRow(
    _ candidate: RankedCandidate,
    badgeTitle: String
  ) -> some View {
    EventCandidateChoiceRow(
      candidate: candidate,
      badgeTitle: badgeTitle,
      isSelected: model.selectedCandidate == candidate,
      isEnabled: model.phase == .recommendations,
      attendancePolicy: model.draft.attendancePolicy,
      accessibilityPrefix: model.accessibilityPrefix
    ) {
      model.selectCandidate(candidate)
    }
  }

  private func createEvent() {
    Task {
      if let event = await model.saveSelectedEvent() {
        onCreated(event)
      } else if case .failed(let failure) = model.phase {
        UIAccessibility.post(
          notification: .announcement,
          argument: EventCreationCopy.message(
            for: failure,
            isRescheduling: model.isRescheduling
          )
        )
      }
    }
  }
}

@MainActor
private struct EventCreationAllCandidatesView: View {
  @Bindable var model: EventCreationModel
  @Environment(\.dismiss) private var dismiss
  @State private var selectedDay: Date?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        VStack(alignment: .leading, spacing: 6) {
          Text("날짜별 가능 시간을 비교하세요")
            .font(.title3.bold())
          Text("참석 가능 인원과 추천 기준 충족 여부를 함께 보여드려요.")
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }

        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 8) {
            ForEach(availableDays, id: \.self) { day in
              dayButton(day)
            }
          }
          .padding(.vertical, 2)
        }

        if !selectedDayEvaluations.isEmpty {
          EventSchedulingCard {
            VStack(alignment: .leading, spacing: 0) {
              if let selectedDay {
                Text(
                  selectedDay,
                  format: .dateTime.month().day().weekday(.wide)
                )
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 10)
              }

              Divider()

              ForEach(
                Array(selectedDayEvaluations.enumerated()),
                id: \.element
              ) { index, evaluation in
                EventCandidateEvaluationRow(
                  evaluation: evaluation,
                  selectedCandidate: model.selectedCandidate,
                  isEnabled: model.phase == .recommendations,
                  attendancePolicy: model.draft.attendancePolicy,
                  accessibilityPrefix: model.accessibilityPrefix
                ) {
                  model.selectEvaluation(evaluation)
                }

                if index < selectedDayEvaluations.count - 1 {
                  Divider()
                    .padding(.leading, 70)
                }
              }
            }
          }
        }

        if selectedDayEvaluations.isEmpty {
          ContentUnavailableView(
            "표시할 시간이 없어요",
            systemImage: "calendar.badge.exclamationmark"
          )
        }
      }
      .padding(16)
    }
    .background(Color(uiColor: .systemGroupedBackground))
    .navigationTitle("전체 가능 시간")
    .navigationBarTitleDisplayMode(.inline)
    .accessibilityIdentifier(model.accessibilityID("all"))
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        Button("완료") { dismiss() }
          .accessibilityIdentifier(model.accessibilityID("all.done"))
      }
    }
    .onAppear {
      selectFirstDayIfNeeded()
      model.recommendationScreenDidAppear()
    }
    .onChange(of: availableDays) { _, _ in selectFirstDayIfNeeded() }
    .onDisappear { model.recommendationScreenDidDisappear() }
  }

  private var availableDays: [Date] {
    let calendar = MoyeobaTime.seoulCalendar()
    return Array(
      Set(model.timelineEvaluations.map { calendar.startOfDay(for: $0.interval.start) })
    ).sorted()
  }

  private var selectedDayEvaluations: [CandidateEvaluation] {
    guard let selectedDay else { return [] }
    let calendar = MoyeobaTime.seoulCalendar()
    return model.timelineEvaluations.filter {
      calendar.isDate($0.interval.start, inSameDayAs: selectedDay)
    }
  }

  private func dayButton(_ day: Date) -> some View {
    let isSelected = selectedDay == day
    return Button {
      selectedDay = day
    } label: {
      VStack(spacing: 2) {
        Text(day, format: .dateTime.weekday(.abbreviated))
          .font(.caption)
        Text(day, format: .dateTime.month().day())
          .font(.subheadline.weight(.semibold))
      }
      .frame(minWidth: 70, minHeight: 48)
      .foregroundStyle(isSelected ? Color.white : Color.primary)
      .background(
        isSelected ? Color.accentColor : Color(uiColor: .secondarySystemGroupedBackground),
        in: RoundedRectangle(cornerRadius: 12)
      )
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .accessibilityIdentifier(
      model.accessibilityID("all.day.\(Int(day.timeIntervalSince1970))")
    )
  }

  private func selectFirstDayIfNeeded() {
    if let selectedDay, availableDays.contains(selectedDay) { return }
    selectedDay = availableDays.first
  }
}

private struct EventCandidateEvaluationRow: View {
  let evaluation: CandidateEvaluation
  let selectedCandidate: RankedCandidate?
  let isEnabled: Bool
  let attendancePolicy: AttendancePolicy
  let accessibilityPrefix: String
  let select: () -> Void

  var body: some View {
    Button(action: select) {
      HStack(spacing: 10) {
        VStack(spacing: 2) {
          Text(evaluation.interval.start, format: .dateTime.hour().minute())
            .font(.subheadline.monospacedDigit().weight(.semibold))
          Text(evaluation.interval.end, format: .dateTime.hour().minute())
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .frame(minWidth: 50)

        Image(
          systemName: evaluation.isSelectable
            ? "checkmark.circle" : "xmark.circle"
        )
        .font(.body.weight(.semibold))
        .foregroundStyle(
          evaluation.isSelectable ? Color.accentColor : Color.orange
        )
        .frame(width: 22)
        .accessibilityHidden(true)

        VStack(alignment: .leading, spacing: 5) {
          HStack {
            Text(
              "\(evaluation.availableParticipantCount)/\(evaluation.totalParticipantCount)명 가능"
            )
            .font(.subheadline.weight(.semibold))
            Spacer()
            if isSelected {
              Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            }
          }

          ProgressView(
            value: Double(evaluation.availableParticipantCount),
            total: Double(max(evaluation.totalParticipantCount, 1))
          )
          .tint(evaluation.isSelectable ? .accentColor : .orange)

          Label(
            policyStatusText,
            systemImage: evaluation.isSelectable
              ? "checkmark.circle" : "xmark.circle"
          )
          .font(.caption)
          .lineLimit(2)
          .foregroundStyle(
            evaluation.isSelectable ? Color.secondary : Color.orange
          )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(.horizontal, 8)
      .padding(.vertical, 9)
      .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
      .background(
        isSelected ? Color.accentColor.opacity(0.1) : Color.clear,
        in: RoundedRectangle(cornerRadius: 10)
      )
      .overlay {
        RoundedRectangle(cornerRadius: 10)
          .stroke(
            isSelected ? Color.accentColor : Color.clear,
            lineWidth: 2
          )
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(!isEnabled || !evaluation.isSelectable)
    .opacity(evaluation.isSelectable ? 1 : 0.72)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      MoyeobaDateText.interval(
        start: evaluation.interval.start,
        end: evaluation.interval.end
      )
    )
    .accessibilityValue(
      "가능 \(evaluation.availableParticipantCount) / 전체 \(evaluation.totalParticipantCount), \(policyStatusText)"
    )
    .accessibilityHint(
      evaluation.isSelectable
        ? "이 시간을 선택합니다."
        : "선택한 추천 기준을 만족하지 않아 선택할 수 없습니다."
    )
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .accessibilityIdentifier(
      "\(accessibilityPrefix).candidate.\(identifier)"
    )
  }

  private var isSelected: Bool {
    selectedCandidate?.candidate.interval == evaluation.interval
      && selectedCandidate?.candidate.sourceRangeID == evaluation.sourceRangeID
  }

  private var policyStatusText: String {
    evaluation.isSelectable
      ? EventCreationCopy.satisfiedStatus(for: attendancePolicy)
      : EventCreationCopy.conflictStatus(
        for: attendancePolicy,
        unavailableParticipantCount:
          evaluation.unavailableRequiredParticipantIDs.count
      )
  }

  private var identifier: String {
    let start = Int(evaluation.interval.start.timeIntervalSince1970)
    let end = Int(evaluation.interval.end.timeIntervalSince1970)
    return "\(start).\(end)"
  }
}

private struct EventCandidateChoiceRow: View {
  let candidate: RankedCandidate
  let badgeTitle: String
  let isSelected: Bool
  let isEnabled: Bool
  let attendancePolicy: AttendancePolicy
  let accessibilityPrefix: String
  let select: () -> Void

  var body: some View {
    Button(action: select) {
      HStack(alignment: .top, spacing: 12) {
        VStack(alignment: .leading, spacing: 8) {
          Text(badgeTitle)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.accentColor.opacity(0.1), in: Capsule())

          Text(
            MoyeobaDateText.interval(
              start: candidate.candidate.interval.start,
              end: candidate.candidate.interval.end
            )
          )
          .font(.title3.bold())
          .foregroundStyle(.primary)

          Label(availabilityText, systemImage: "person.2.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)

          ForEach(reasonTexts.prefix(2), id: \.self) { reason in
            Label(reason, systemImage: "sparkles")
              .font(.footnote)
              .foregroundStyle(.secondary)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)

        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
          .font(.title3)
          .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
          .accessibilityHidden(true)
      }
      .padding(16)
      .background(
        Color(uiColor: .secondarySystemGroupedBackground),
        in: RoundedRectangle(cornerRadius: 16)
      )
      .overlay {
        RoundedRectangle(cornerRadius: 16)
          .stroke(
            isSelected ? Color.accentColor : Color.secondary.opacity(0.12),
            lineWidth: isSelected ? 2 : 1
          )
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(!isEnabled)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      MoyeobaDateText.interval(
        start: candidate.candidate.interval.start,
        end: candidate.candidate.interval.end
      )
    )
    .accessibilityValue(factTexts.joined(separator: ", "))
    .accessibilityHint("이 시간을 선택합니다.")
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .accessibilityIdentifier(
      "\(accessibilityPrefix).candidate.\(EventCreationCopy.identifier(for: candidate))"
    )
  }

  private var factTexts: [String] {
    candidate.facts.map {
      EventCreationCopy.text(for: $0, attendancePolicy: attendancePolicy)
    }
  }

  private var availabilityText: String {
    for fact in candidate.facts {
      if case .availableParticipants(let count, let total) = fact {
        return "총 \(total)명 중 \(count)명 참석 가능"
      }
    }
    return "참석 가능 인원 확인"
  }

  private var reasonTexts: [String] {
    candidate.facts.compactMap { fact in
      if case .availableParticipants = fact { return nil }
      return EventCreationCopy.text(
        for: fact,
        attendancePolicy: attendancePolicy
      )
    }
  }
}

private struct EventCreationNoCandidatesView: View {
  @Bindable var model: EventCreationModel
  let reasons: Set<NoCandidateReason>
  let onModify: () -> Void
  let onCompleted: (Event) -> Void

  var body: some View {
    List {
      if let baselineEvent = model.baselineEvent {
        Section("현재 일정") {
          Button {
            completeWithBaseline()
          } label: {
            VStack(alignment: .leading, spacing: 4) {
              Text("현재 일정 유지")
                .font(.headline)
              Text(
                MoyeobaDateText.interval(
                  start: baselineEvent.start,
                  end: baselineEvent.end
                )
              )
              .font(.subheadline)
              .foregroundStyle(.secondary)
            }
          }
          .accessibilityIdentifier("event.reschedule.baseline")
        }
      }

      AppleCalendarManualFallbackNotice(model: model)

      Section {
        ContentUnavailableView(
          model.isRescheduling
            ? "새로 선택할 시간이 없어요" : "가능한 시간이 없어요",
          systemImage: "calendar.badge.exclamationmark",
          description: Text(
            model.isRescheduling
              ? "현재 일정을 유지하거나 조건을 바꾸고 다시 찾아보세요."
              : "조건을 바꾸고 다시 찾아보세요."
          )
        )
      }

      if !reasonTexts.isEmpty {
        Section("확인할 조건") {
          ForEach(reasonTexts, id: \.self) { reason in
            Label(reason, systemImage: "info.circle")
          }
        }
      }

      if !model.timelineEvaluations.isEmpty {
        Section {
          NavigationLink {
            EventCreationAllCandidatesView(model: model)
          } label: {
            LabeledContent(
              "다른 시간 살펴보기",
              value: "\(model.timelineEvaluations.count)개 시간"
            )
          }
        }
      }

      Section {
        Button("조건 수정", action: onModify)
          .frame(maxWidth: .infinity)
          .buttonStyle(.borderedProminent)
          .accessibilityIdentifier(model.accessibilityID("modify"))
      }
    }
    .navigationTitle("가능한 시간")
    .navigationBarTitleDisplayMode(.inline)
    .accessibilityIdentifier(model.accessibilityID("no-candidates"))
    .onAppear { model.recommendationScreenDidAppear() }
    .onDisappear { model.recommendationScreenDidDisappear() }
  }

  private var reasonTexts: [String] {
    reasons.map {
      EventCreationCopy.text(
        for: $0,
        attendancePolicy: model.draft.attendancePolicy
      )
    }.sorted()
  }

  private func completeWithBaseline() {
    model.selectBaseline()
    Task {
      if let event = await model.saveSelectedEvent() {
        onCompleted(event)
      }
    }
  }
}

private enum EventCreationCopy {
  static func title(for policy: AttendancePolicy) -> String {
    switch policy {
    case .everyone:
      "전원 가능한 시간"
    case .allOrganizers:
      "운영진 전원 가능한 시간"
    case .maximizeAttendance:
      "가장 많이 참여할 수 있는 시간"
    }
  }

  static func description(for policy: AttendancePolicy) -> String {
    switch policy {
    case .everyone:
      "선택한 참가자 모두가 가능한 시간만 추천해요."
    case .allOrganizers:
      "선택한 참가자 중 운영진 모두가 가능한 시간만 추천해요."
    case .maximizeAttendance:
      "참석 가능한 인원이 많은 시간을 우선 추천해요."
    }
  }

  static func satisfiedStatus(for policy: AttendancePolicy) -> String {
    switch policy {
    case .everyone:
      "참가자 전원 가능"
    case .allOrganizers:
      "운영진 전원 가능"
    case .maximizeAttendance:
      "참석 가능 인원 우선"
    }
  }

  static func conflictStatus(
    for policy: AttendancePolicy,
    unavailableParticipantCount: Int
  ) -> String {
    switch policy {
    case .everyone:
      "참가자 \(unavailableParticipantCount)명 일정 충돌"
    case .allOrganizers:
      "운영진 \(unavailableParticipantCount)명 일정 충돌"
    case .maximizeAttendance:
      "참석 가능 인원 우선"
    }
  }

  static func title(for preset: EventSearchHorizonPreset) -> String {
    switch preset {
    case .todayIncludedThreeDays:
      "오늘 포함 3일"
    case .todayIncludedOneWeek:
      "오늘 포함 1주"
    case .todayIncludedTwoWeeks:
      "오늘 포함 2주"
    case .custom:
      "직접 선택"
    }
  }

  static func title(for status: EventAvailabilityOverrideStatus) -> String {
    switch status {
    case .automatic:
      "자동"
    case .available:
      "가능"
    case .unavailable:
      "불가능"
    }
  }

  static func title(for preset: EventAvoidancePreset) -> String {
    switch preset {
    case .lunch:
      "점심 (12:00–13:30)"
    case .dinner:
      "저녁 (18:00–19:30)"
    case .weekdayMorningCommute:
      "평일 출근 (08:00–09:30)"
    case .weekdayEveningCommute:
      "평일 퇴근 (17:30–19:30)"
    }
  }

  static func title(for ordering: EventTimeOrdering) -> String {
    switch ordering {
    case .standard:
      "기본"
    case .earlier:
      "하루 중 이른 시간 우선"
    case .later:
      "하루 중 늦은 시간 우선"
    }
  }

  static func text(
    for fact: RecommendationFact,
    attendancePolicy: AttendancePolicy
  ) -> String {
    switch fact {
    case .availableParticipants(let count, let total):
      "총 \(total)명 중 \(count)명 참석 가능"
    case .allRequiredParticipantsAvailable:
      satisfiedStatus(for: attendancePolicy)
    case .avoidedWindowOverlapMinutes(let minutes):
      minutes == 0
        ? "피하고 싶은 시간과 겹치지 않아요"
        : "피하고 싶은 시간과 \(minutes)분 겹쳐요"
    case .earlierAmongEquivalentCandidates:
      "비슷한 조건 중 더 이른 시간이에요"
    case .laterAmongEquivalentCandidates:
      "비슷한 조건 중 더 늦은 시간이에요"
    @unknown default:
      "추천 조건을 만족해요"
    }
  }

  static func text(
    for reason: NoCandidateReason,
    attendancePolicy: AttendancePolicy
  ) -> String {
    switch reason {
    case .noCandidateRanges:
      "가능한 날짜와 시간 범위를 추가해 주세요."
    case .candidateRangeTooShort:
      "선택한 시간 범위가 모임 길이보다 짧아요."
    case .searchHorizonTooShort:
      "선택한 만남 기한 전에는 모임 길이만큼 남은 시간이 없어요."
    case .requiredParticipantUnavailable:
      switch attendancePolicy {
      case .everyone:
        "참가자 전원이 가능한 시간이 없어요."
      case .allOrganizers:
        "운영진 전원이 가능한 시간이 없어요."
      case .maximizeAttendance:
        "선택한 기준을 만족하는 시간이 없어요."
      }
    @unknown default:
      "입력한 조건에서 가능한 시간이 없어요."
    }
  }

  static func message(
    for failure: EventCreationFailure,
    isRescheduling: Bool = false
  ) -> String {
    switch failure {
    case .input(let error):
      inputMessage(error, isRescheduling: isRescheduling)
    case .schedulingScope(let error):
      schedulingScopeMessage(error)
    case .scheduling(let error):
      schedulingMessage(error)
    case .availabilityUnavailable:
      "참가자 일정을 불러오지 못했어요. 다시 시도해 주세요."
    case .creationUnavailable:
      isRescheduling
        ? "시간을 변경하지 못했어요. 다시 시도해 주세요."
        : "모임을 저장하지 못했어요. 다시 시도해 주세요."
    }
  }

  static func identifier(for candidate: RankedCandidate) -> String {
    let start = Int(candidate.candidate.interval.start.timeIntervalSince1970)
    let end = Int(candidate.candidate.interval.end.timeIntervalSince1970)
    return "\(start).\(end)"
  }

  private static func inputMessage(
    _ error: EventCreationInputError,
    isRescheduling: Bool
  ) -> String {
    switch error {
    case .emptyTitle:
      "모임 이름을 입력해 주세요."
    case .unknownGroup:
      "만들 그룹을 선택해 주세요."
    case .creatorNotInGroup:
      "현재 사용자가 속한 그룹을 선택해 주세요."
    case .noParticipants:
      isRescheduling
        ? "현재 참여자가 없어 시간을 다시 정할 수 없어요."
        : "참가자를 한 명 이상 선택해 주세요."
    case .duplicateParticipant:
      "중복된 참가자가 있어요."
    case .participantNotInGroup:
      "그룹에 속하지 않은 참가자가 있어요."
    case .creatorNotSelected:
      "주최자는 참가자에 포함해 주세요."
    case .noSelectedOrganizers:
      "운영진 추천 기준을 사용하려면 운영진을 한 명 이상 포함해 주세요."
    case .invalidCapacity:
      "정원은 1명 이상이어야 해요."
    case .invalidCandidateRange:
      "종료 시간은 시작 시간보다 늦어야 해요."
    case .candidateRangeCrossesSeoulDate, .selectedCandidateCrossesSeoulDate:
      "가능한 시간은 하나의 날짜 안에 있어야 해요."
    }
  }

  private static func schedulingMessage(
    _ error: SchedulingInputError
  ) -> String {
    switch error {
    case .invalidDuration:
      "모임 길이는 30분 단위로 선택해 주세요."
    case .unalignedCandidateRange:
      "가능한 시간의 경계를 30분 단위로 맞춰 주세요."
    default:
      "입력한 날짜, 시간과 참가자 조건을 확인해 주세요."
    }
  }

  private static func schedulingScopeMessage(
    _ error: EventSchedulingScopeError
  ) -> String {
    switch error {
    case .deadlineExpired:
      "조율 기한이 지났어요. 마지막 날짜와 시간을 다시 정하거나 그룹 화면에서 세션을 취소해 주세요."
    case .searchHorizonExceedsMaximumDays:
      "검색 범위는 오늘 포함 최대 14일까지 선택할 수 있어요."
    case .unalignedRangeOverride, .unalignedAvailabilityOverrideCell:
      "시간 범위를 30분 경계에 맞춰 주세요."
    case .rangeOverrideCrossesSeoulDate:
      "날짜별 시간 범위는 같은 날짜 안에 있어야 해요."
    default:
      "검색 날짜와 시간 범위를 확인해 주세요."
    }
  }
}
