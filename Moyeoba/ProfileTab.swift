import SwiftUI

struct ProfileTabRoot: View {
  let catalog: DemoCatalog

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
              Label(group.name, systemImage: "person.3")
            }
          }
        }
      }
      .navigationTitle("내 정보")
    }
  }

  private var currentUserGroups: [Group] {
    catalog.groups.filter {
      $0.memberIDs.contains(catalog.currentUser.id)
    }
  }
}
