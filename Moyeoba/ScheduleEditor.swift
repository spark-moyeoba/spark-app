import SwiftUI
import UIKit

@MainActor
struct ScheduleEditorView: View {
  private enum Field: Hashable {
    case title
  }

  @Bindable var model: ScheduleTabModel
  @State private var isDeleteConfirmationPresented = false
  @FocusState private var focusedField: Field?

  var body: some View {
    NavigationStack {
      Form {
        Section("일정") {
          TextField("일정 이름", text: $model.draft.title)
            .textInputAutocapitalization(.never)
            .submitLabel(.done)
            .focused($focusedField, equals: .title)
            .onSubmit { focusedField = nil }
            .accessibilityIdentifier("schedule.form.title")

          if model.validationError == .emptyTitle {
            validationLabel(.emptyTitle)
          }
        }

        Section("시간") {
          DatePicker(
            "시작",
            selection: $model.draft.start,
            displayedComponents: [.date, .hourAndMinute]
          )
          .accessibilityIdentifier("schedule.form.start")

          DatePicker(
            "종료",
            selection: $model.draft.end,
            displayedComponents: [.date, .hourAndMinute]
          )
          .accessibilityIdentifier("schedule.form.end")

          if model.validationError == .invalidInterval {
            validationLabel(.invalidInterval)
          }
        }

        if !isEditing {
          Section {
            Toggle(
              "매주 반복",
              isOn: Binding(
                get: { model.draft.repeatUntil != nil },
                set: { model.setWeeklyRepeat($0) }
              )
            )
            .accessibilityIdentifier("schedule.form.weekly")
            if model.draft.repeatUntil != nil {
              DatePicker(
                "반복 종료일",
                selection: Binding(
                  get: { model.draft.repeatUntil ?? model.draft.start },
                  set: { model.draft.repeatUntil = $0 }
                ), displayedComponents: .date
              )
              .accessibilityIdentifier("schedule.form.repeat-until")
              ForEach(Array(zip([2, 3, 4, 5, 6, 7, 1], CalendarPage.weekdays)), id: \.0) {
                weekday, title in
                Toggle(
                  "\(title)요일",
                  isOn: Binding(
                    get: { model.draft.weekdays.contains(weekday) },
                    set: { selected in
                      if selected {
                        model.draft.weekdays.insert(weekday)
                      } else {
                        model.draft.weekdays.remove(weekday)
                      }
                    }
                  )
                )
                .accessibilityIdentifier("schedule.form.weekday.\(weekday)")
              }
              if let error = model.validationError,
                error != .emptyTitle, error != .invalidInterval
              {
                validationLabel(error)
              }
            }
          } header: {
            Text("정기 시간표")
          } footer: {
            Text("선택한 기간과 요일에 매주 등록해요. 각 날짜를 수정하거나 이번 주·전체 묶음을 삭제할 수 있어요.")
          }
        }

        if let mutationFailure = model.mutationFailure {
          Section {
            Label(
              mutationFailure.message,
              systemImage: "exclamationmark.triangle.fill"
            )
            .foregroundStyle(.red)
            .accessibilityIdentifier("schedule.form.error")
          }
        }

        if isEditing {
          Section {
            Button("일정 삭제", role: .destructive) {
              isDeleteConfirmationPresented = true
            }
            .accessibilityIdentifier("schedule.form.delete")
          }
        }
      }
      .disabled(model.isMutating)
      .scrollDismissesKeyboard(.interactively)
      .navigationTitle(navigationTitle)
      .navigationBarTitleDisplayMode(.inline)
      .accessibilityIdentifier("schedule.form")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("취소") {
            model.dismissEditor()
          }
          .disabled(model.isMutating)
          .accessibilityIdentifier("schedule.form.cancel")
        }

        ToolbarItem(placement: .confirmationAction) {
          Button("저장") {
            Task {
              await model.savePresentedSchedule()
              handleSubmissionFeedback()
            }
          }
          .disabled(model.isMutating)
          .accessibilityIdentifier("schedule.form.save")
        }
      }
      .overlay {
        if model.isMutating {
          ProgressView(
            model.mutationPhase == .deleting ? "삭제 중" : "저장 중"
          )
          .padding()
          .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
          .accessibilityIdentifier("schedule.form.progress")
        }
      }
    }
    .environment(\.calendar, MoyeobaTime.seoulCalendar())
    .environment(\.timeZone, MoyeobaTime.seoulCalendar().timeZone)
    .interactiveDismissDisabled(model.isMutating)
    .onChange(of: model.draft) {
      model.clearEditorErrors()
    }
    .confirmationDialog(
      "일정을 삭제할까요?",
      isPresented: $isDeleteConfirmationPresented,
      titleVisibility: .visible
    ) {
      Button("이번 일정만 삭제", role: .destructive) {
        Task { await model.deletePresentedSchedule() }
      }
      .accessibilityIdentifier("schedule.delete.confirm")
      if model.relatedSchedules.count > 1 {
        Button("이번 주만 삭제 (\(model.deletionCount(.week))개)", role: .destructive) {
          Task { await model.deletePresentedSchedule(scope: .week) }
        }
        Button("전부 삭제 (\(model.deletionCount(.all))개)", role: .destructive) {
          Task { await model.deletePresentedSchedule(scope: .all) }
        }
      }
      Button("취소", role: .cancel) {}
    } message: {
      Text(model.inferredSeries && model.relatedSchedules.count > 1 ? "이전 버전에서 만든 일정입니다. 전체 삭제는 같은 이름·요일·시간의 일정들을 지웁니다. 삭제 개수를 확인해 주세요." : "삭제한 일정은 복구할 수 없어요. 이번 주는 선택한 일정이 속한 월요일~일요일입니다.")
    }
  }

  private var isEditing: Bool {
    if case .edit = model.editorSelection {
      return true
    }
    return false
  }

  private var navigationTitle: String {
    isEditing ? "일정 수정" : (model.draft.repeatUntil != nil ? "정기 시간표 등록" : "일정 등록")
  }

  private func validationLabel(
    _ error: ScheduleFormValidationError
  ) -> some View {
    Label(
      error.message,
      systemImage: "exclamationmark.circle.fill"
    )
    .foregroundStyle(.red)
    .accessibilityIdentifier(error.accessibilityIdentifier)
  }

  private func handleSubmissionFeedback() {
    if let validationError = model.validationError {
      if validationError == .emptyTitle {
        focusedField = .title
      } else {
        focusedField = nil
      }
      UIAccessibility.post(
        notification: .announcement,
        argument: validationError.message
      )
    } else if let mutationFailure = model.mutationFailure {
      UIAccessibility.post(
        notification: .announcement,
        argument: mutationFailure.message
      )
    }
  }
}
