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
      Button("삭제", role: .destructive) {
        Task { await model.deletePresentedSchedule() }
      }
      .accessibilityIdentifier("schedule.delete.confirm")
      Button("취소", role: .cancel) {}
    } message: {
      Text("삭제한 일정은 현재 앱 실행 중에 복구할 수 없어요.")
    }
  }

  private var isEditing: Bool {
    if case .edit = model.editorSelection {
      return true
    }
    return false
  }

  private var navigationTitle: String {
    isEditing ? "일정 수정" : "일정 등록"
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
