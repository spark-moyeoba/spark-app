import EventKit
import SwiftUI

@MainActor
struct LiveSchedulingView: View {
  @Bindable var model: LiveSchedulingModel
  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var scenePhase
  @State private var cancelConfirmation = false
  private let calendar = MoyeobaTime.seoulCalendar()

  var body: some View {
    NavigationStack {
      Form {
        Section("활동") {
          TextField("활동 이름", text: $model.draft.title)
          Picker("소요 시간", selection: $model.draft.durationMinutes) {
            ForEach(Array(stride(from: 30, through: 480, by: 30)), id: \.self) { Text("\($0)분").tag($0) }
          }
          Picker("참석 기준", selection: $model.draft.attendancePolicy) {
            Text("전원 가능").tag(AttendancePolicy.everyone)
            Text("운영진 전원 가능").tag(AttendancePolicy.allOrganizers)
            Text("최대 인원 가능").tag(AttendancePolicy.maximizeAttendance)
          }
        }
        Section("참가 대상") {
          if let group = model.workspace.groups.first(where: { $0.id == model.groupID }) {
            ForEach(group.members) { member in
              Toggle(member.displayName, isOn: Binding(get: { model.draft.participantIDs.contains(member.id) }, set: { selected in
                model.draft.participantIDs.removeAll { $0 == member.id }
                if selected { model.draft.participantIDs.append(member.id) }
              }))
              .disabled(model.rescheduleOf != nil || member.id == model.workspace.profile.member.id)
            }
          }
          Button("현재 멤버·참여 명단 반영") { Task { await model.refreshTargets() } }
        }
        Section {
          DatePicker("검색 시작일", selection: Binding(get: { model.draft.schedulingScope.searchStartDay }, set: { date in
            model.draft.schedulingScope.searchStartDay = calendar.startOfDay(for: date)
            model.draft.schedulingScope = EventSchedulingScopeMaterializer().pruningOutOfScopeValues(model.draft.schedulingScope, evaluationNow: model.workspace.clock.now())
          }), displayedComponents: .date)
          DatePicker("후보 종료 기한", selection: $model.draft.schedulingScope.latestCandidateEnd, displayedComponents: [.date, .hourAndMinute])
          Button("오늘부터 3일로 변경") {
            model.draft.schedulingScope = EventSchedulingScopeMaterializer().defaultScope(capturedNow: model.workspace.clock.now())
          }
          NavigationLink("날짜별 검색 시간") { ranges }
          NavigationLink("내 가능 시간 직접 지정") { availability }
        } header: { Text("검색 범위") } footer: {
          Text("최대 14일, 기본 시간은 매일 09:00~18:00입니다. 다시 열어도 기한은 자동으로 늘어나지 않습니다.")
        }
        Section("추천 선호") {
          Toggle("내 Apple Calendar 반영", isOn: $model.includesAppleCalendar)
          Picker("시간 순서", selection: $model.draft.timeOrdering) {
            Text("기본").tag(EventTimeOrdering.standard)
            Text("이른 시간").tag(EventTimeOrdering.earlier)
            Text("늦은 시간").tag(EventTimeOrdering.later)
          }
          ForEach(EventAvoidancePreset.allCases, id: \.self) { preset in
            Toggle(preferenceName(preset), isOn: Binding(get: { model.draft.avoidancePresets.contains(preset) }, set: { enabled in
              if enabled { model.draft.avoidancePresets.insert(preset) } else { model.draft.avoidancePresets.remove(preset) }
            }))
          }
        }
        Section {
          Button("저장하고 추천 계산") { Task { await model.calculate() } }
            .disabled(model.draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          if model.saving { ProgressView() }
          if let message = model.errorMessage { Text(message).foregroundStyle(.red) }
          if !model.missingMembers.isEmpty { Text("시간표 게시 대기: " + model.missingMembers.joined(separator: ", ")) }
        }
        if !model.candidates.isEmpty {
          Section("추천 시간") {
            ForEach(model.candidates, id: \.self) { candidate in
              Button {
                Task { if await model.confirm(candidate) { dismiss() } }
              } label: {
                VStack(alignment: .leading, spacing: 4) {
                  Text(MoyeobaDateText.dateAndTime(candidate.candidate.interval.start))
                  Text("~ " + MoyeobaDateText.time(candidate.candidate.interval.end))
                  Text("\(candidate.candidate.availableParticipantCount)/\(candidate.candidate.totalParticipantCount)명 가능").font(.caption)
                  Text("이 시간으로 확정").font(.caption)
                }
              }
            }
          }
        }
        if model.revision != nil {
          Button("조율 취소", role: .destructive) { cancelConfirmation = true }
        }
      }
      .environment(\.calendar, calendar).environment(\.timeZone, calendar.timeZone)
      .disabled(model.saving)
      .navigationTitle(model.rescheduleOf == nil ? "일정 조율" : "활동 재조율")
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() }.disabled(model.saving) } }
      .confirmationDialog("저장한 조율을 취소할까요?", isPresented: $cancelConfirmation) {
        Button("조율 취소", role: .destructive) { Task { if await model.cancel() { dismiss() } } }
      }
      .onChange(of: scenePhase) { _, value in if value == .active { model.invalidate() } }
      .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in
        if model.includesAppleCalendar { model.invalidate() }
      }
      .interactiveDismissDisabled(model.saving)
    }
  }

  private var days: [Date] {
    let scope = model.draft.schedulingScope
    return (0..<14).compactMap { calendar.date(byAdding: .day, value: $0, to: scope.searchStartDay) }
      .filter { $0 < scope.latestCandidateEnd }
  }

  private var ranges: some View {
    List {
      ForEach(days, id: \.self) { day in
        Section(MoyeobaDateText.dateIdentifier(day)) {
          let custom = model.draft.schedulingScope.rangeOverrides.first { $0.day == day }
          Toggle("이 날짜 제외", isOn: Binding(get: { custom?.ranges.isEmpty == true }, set: { excluded in
            setRanges(excluded ? [] : nil, day: day)
          }))
          ForEach(custom?.ranges ?? []) { range in
            DatePicker("시작", selection: rangeBinding(day: day, range: range, start: true), displayedComponents: .hourAndMinute)
            DatePicker("종료", selection: rangeBinding(day: day, range: range, start: false), displayedComponents: .hourAndMinute)
            Button("시간 구간 삭제", role: .destructive) { setRanges(custom?.ranges.filter { $0.id != range.id } ?? [], day: day) }
          }
          Button("시간 구간 추가") {
            let start = day.addingTimeInterval(9 * 3600)
            setRanges((custom?.ranges ?? []) + [.init(id: UUID(), start: start, end: start.addingTimeInterval(9 * 3600))], day: day)
          }
          if custom != nil { Button("기본 시간으로 복원") { setRanges(nil, day: day) } }
        }
      }
    }.navigationTitle("검색 시간 · 30분 단위")
  }

  private var availability: some View {
    List {
      Section { Text("직접 지정은 이 조율의 내 시간에만 적용됩니다. '가능'은 내 일정과 30분 여유 시간을 덮어씁니다.") }
      ForEach(days, id: \.self) { day in
        NavigationLink(MoyeobaDateText.dateIdentifier(day)) {
          List {
            ForEach(overrideCells(on: day), id: \.self) { cell in
              Picker(MoyeobaDateText.time(cell), selection: Binding(get: {
                model.draft.schedulingScope.availabilityOverrides.first { $0.cellStart == cell }?.status ?? .automatic
              }, set: { status in
                model.draft.schedulingScope.availabilityOverrides.removeAll { $0.cellStart == cell }
                if status != .automatic { model.draft.schedulingScope.availabilityOverrides.append(.init(cellStart: cell, status: status)) }
              })) {
                Text("자동").tag(EventAvailabilityOverrideStatus.automatic)
                Text("가능").tag(EventAvailabilityOverrideStatus.available)
                Text("불가능").tag(EventAvailabilityOverrideStatus.unavailable)
              }
            }
          }.navigationTitle(MoyeobaDateText.dateIdentifier(day))
        }
      }
    }.navigationTitle("내 가능 시간")
  }

  private func overrideCells(on day: Date) -> [Date] {
    let result = try? EventSchedulingScopeMaterializer().materialize(model.draft.schedulingScope, evaluationNow: model.workspace.clock.now())
    return Array(Set((result?.candidateRanges ?? []).flatMap { range -> [Date] in
      guard calendar.isDate(range.interval.start, inSameDayAs: day) else { return [] }
      return stride(from: range.interval.start.timeIntervalSince1970, to: min(range.interval.end, model.draft.schedulingScope.latestCandidateEnd).timeIntervalSince1970, by: 1800).map { Date(timeIntervalSince1970: $0) }
    })).sorted()
  }

  private func setRanges(_ ranges: [EventCandidateRangeDraft]?, day: Date) {
    model.draft.schedulingScope.rangeOverrides.removeAll { $0.day == day }
    if let ranges { model.draft.schedulingScope.rangeOverrides.append(.init(day: day, ranges: ranges)) }
    model.draft.schedulingScope = EventSchedulingScopeMaterializer().pruningOutOfScopeValues(model.draft.schedulingScope, evaluationNow: model.workspace.clock.now())
  }
  private func rangeBinding(day: Date, range: EventCandidateRangeDraft, start: Bool) -> Binding<Date> {
    Binding(get: { start ? range.start : range.end }, set: { value in
      var ranges = model.draft.schedulingScope.rangeOverrides.first { $0.day == day }?.ranges ?? []
      guard let index = ranges.firstIndex(where: { $0.id == range.id }) else { return }
      let rounded = Date(timeIntervalSince1970: (value.timeIntervalSince1970 / 1800).rounded() * 1800)
      if start { ranges[index].start = rounded } else { ranges[index].end = rounded }
      setRanges(ranges, day: day)
    })
  }
  private func preferenceName(_ preset: EventAvoidancePreset) -> String {
    switch preset {
    case .lunch: "점심 시간 피하기"
    case .dinner: "저녁 시간 피하기"
    case .weekdayMorningCommute: "평일 출근 시간 피하기"
    case .weekdayEveningCommute: "평일 퇴근 시간 피하기"
    }
  }
}
