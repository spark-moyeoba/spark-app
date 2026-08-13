import SwiftUI

struct ProfileTabRoot: View {
  let catalog: DemoCatalog
  let onResetRequest: (() -> Void)?

  init(
    catalog: DemoCatalog,
    onResetRequest: (() -> Void)? = nil
  ) {
    self.catalog = catalog
    self.onResetRequest = onResetRequest
  }

  var body: some View {
    NavigationStack {
      List {
        Section {
          HStack(spacing: 16) {
            Image(systemName: "person.crop.circle.fill")
              .font(.system(size: 52))
              .foregroundStyle(.tint)
              .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
              Text(catalog.currentUser.displayName)
                .font(.title2.bold())
                .accessibilityIdentifier("profile.name")
              Text(catalog.currentUser.emailAddress)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("profile.email")
            }
          }
          .padding(.vertical, 8)

          Label(
            catalog.currentUser.isVerified
              ? "학교 이메일 인증됨"
              : "학교 이메일 인증 필요",
            systemImage: catalog.currentUser.isVerified
              ? "checkmark.seal.fill"
              : "exclamationmark.triangle"
          )
          .foregroundStyle(
            catalog.currentUser.isVerified ? Color.green : Color.orange
          )
          .accessibilityLabel(
            catalog.currentUser.isVerified
              ? "학교 이메일 인증됨"
              : "학교 이메일 인증 필요"
          )
          .accessibilityIdentifier("profile.verified")
        }

        Section("소속 그룹") {
          if currentUserGroups.isEmpty {
            Text("소속 그룹 없음")
              .foregroundStyle(.secondary)
          } else {
            ForEach(currentUserGroups) { group in
              HStack {
                Label(group.name, systemImage: "person.3")
                Spacer()
                if let role = group.role(of: catalog.currentUser.id) {
                  Text(role.displayName)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier(
                      "profile.group.\(group.id.uuidString.lowercased()).role"
                    )
                }
              }
            }
          }
        }

        if let onResetRequest {
          Section {
            Button("앱 데이터 초기화", role: .destructive) {
              onResetRequest()
            }
            .accessibilityIdentifier("profile.reset")
          } header: {
            Text("앱 데이터")
          } footer: {
            Text("Apple Calendar 일정과 외부 공유 결과는 변경하지 않습니다.")
          }
        }
      }
      .navigationTitle("내 정보")
    }
  }

  private var currentUserGroups: [Group] {
    catalog.groups.filter {
      $0.role(of: catalog.currentUser.id) != nil
    }
  }
}

private extension GroupMemberRole {
  var displayName: String {
    switch self {
    case .organizer:
      "운영진"
    case .member:
      "일반 구성원"
    }
  }
}
