import AuthenticationServices
import SwiftUI

@MainActor
struct LiveAccountRoot: View {
  @Bindable var model: AccountSessionModel
  @State private var workspace: LiveWorkspace?
  @State private var nonce: AppleLoginNonce?
  @State private var name = ""
  @State private var loginError: String?
  @State private var showingPrivacy = false
  @State private var showingUsernameLogin = false
  @State private var confirmingLogout = false

  var body: some View {
    SwiftUI.Group {
      switch model.state {
      case .signedOut:
        VStack(spacing: 20) {
          Text("모여바").font(.largeTitle.bold())
          Text("함께할 모임을 만들고 활동에 참여해 보세요.").foregroundStyle(.secondary)
          SignInWithAppleButton(.signIn) { request in
            do {
              let value = try AppleLoginNonce.make(); nonce = value
              request.requestedScopes = [.fullName, .email]; request.nonce = value.hash
            } catch { loginError = LiveError.message(for: error) }
          } onCompletion: { result in
            switch result {
            case .success(let authorization):
              guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                let data = credential.identityToken, let token = String(data: data, encoding: .utf8), let nonce
              else { loginError = "Apple 로그인 정보를 확인하지 못했습니다."; return }
              let displayName = credential.fullName.map { PersonNameComponentsFormatter().string(from: $0) }
              Task { await model.signIn(idToken: token, nonce: nonce.raw, displayName: displayName?.isEmpty == false ? displayName : nil, email: credential.email) }
            case .failure(let error):
              if (error as? ASAuthorizationError)?.code != .canceled { loginError = "Apple 로그인을 완료하지 못했습니다. 다시 시도해 주세요." }
            }
            nonce = nil
          }
          .frame(height: 48).disabled(!model.canSignIn).accessibilityIdentifier("account.apple-sign-in")
          Button("아이디로 로그인 · 회원가입") { showingUsernameLogin = true }
            .buttonStyle(.borderedProminent).accessibilityIdentifier("account.username-sign-in")
          Button("개인정보 처리 안내") { showingPrivacy = true }
          if let message = model.cleanupError ?? loginError { Text(message).foregroundStyle(.red) }
          if model.cleanupPending {
            if model.cleanupError != nil { Button("로그아웃 정리 다시 시도") { Task { await model.retry() } } }
            else { ProgressView("로그아웃 마무리 중") }
          }
        }.padding(28)
      case .restoring, .authenticating, .loading:
        VStack(spacing: 20) {
          ProgressView("계정을 확인하고 있습니다")
          Button("로그아웃", role: .destructive) { confirmingLogout = true }
        }
      case .needsName:
        NavigationStack {
          Form {
            Section("모임에서 사용할 이름") { TextField("이름", text: $name).accessibilityIdentifier("account.display-name") }
            Button("계속") { Task { await model.completeName(name) } }
              .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
              .accessibilityIdentifier("account.complete-name")
            Button("로그아웃", role: .destructive) { confirmingLogout = true }
          }.navigationTitle("이름 입력")
        }
      case .ready:
        if let workspace { LiveAppShell(workspace: workspace, account: model) }
        else { ProgressView("모임을 불러오는 중") }
      case .failed(let error):
        ContentUnavailableView {
          Label("계정을 확인해 주세요", systemImage: "person.crop.circle.badge.exclamationmark")
        } description: { Text(error.message) } actions: {
          Button("다시 시도") { Task { await model.retry() } }
          Button("로그아웃", role: .destructive) { confirmingLogout = true }
        }
      }
    }
    .confirmationDialog("로그아웃할까요?", isPresented: $confirmingLogout, titleVisibility: .visible) {
      Button("로그아웃", role: .destructive) { Task { await model.logout() } }
      Button("취소", role: .cancel) {}
    } message: { Text("이 기기의 시간표는 보관되며 같은 계정으로 다시 로그인하면 볼 수 있습니다.") }
    .task { await model.start() }
    .sheet(isPresented: $showingPrivacy) { PrivacyNoticeView() }
    .sheet(isPresented: $showingUsernameLogin) { UsernameAccountLoginView(model: model) }
    .onChange(of: model.state, initial: true) { _, _ in configureWorkspace() }
    .onChange(of: model.generation) { _, _ in workspace?.deactivate(); workspace = nil }
    .environment(\.calendar, MoyeobaTime.seoulCalendar())
    .environment(\.timeZone, MoyeobaTime.seoulCalendar().timeZone)
    .environment(\.locale, Locale(identifier: "ko_KR"))
  }

  private func configureWorkspace() {
    guard case .ready(let profile) = model.state else { workspace?.deactivate(); workspace = nil; return }
    guard workspace == nil else { return }
    let generation = model.generation
    let api = AccountScopedAPI(base: model.api, accountID: profile.member.id, isCurrent: {
      model.generation == generation && model.accountID == profile.member.id
    }, authenticationFailed: { await model.logout() })
    let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Moyeoba", isDirectory: true)
    var schedules: DeviceScheduleRepository?
    var storageError: String?
    do {
      let store = try DeviceAccountStore(fileURL: directory.appendingPathComponent("device-account-v3.json"),
        legacyURL: directory.appendingPathComponent("app-snapshot-v1.json"), accountID: profile.member.id)
      schedules = DeviceScheduleRepository(accountID: profile.member.id, store: store, api: api)
    } catch {
      storageError = "기기의 시간표를 열지 못했습니다. 저장된 파일은 보존되어 있습니다. 앱을 다시 실행해 주세요."
    }
    workspace = LiveWorkspace(profile: profile, api: api, schedules: schedules, scheduleStorageError: storageError,
      authenticationFailed: { await model.logout() })
  }
}

@MainActor
private struct UsernameAccountLoginView: View {
  let model: AccountSessionModel
  @Environment(\.dismiss) private var dismiss
  @State private var username = ""
  @State private var password = ""
  @State private var confirmation = ""
  @State private var registering = false

  var body: some View {
    NavigationStack {
      Form {
        Picker("계정", selection: $registering) {
          Text("로그인").tag(false)
          Text("회원가입").tag(true)
        }.pickerStyle(.segmented)
        Section {
          TextField("아이디", text: $username).textContentType(.username)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
          SecureField("비밀번호", text: $password).textContentType(registering ? .newPassword : .password)
          if registering { SecureField("비밀번호 확인", text: $confirmation).textContentType(.newPassword) }
        } footer: {
          Text(registering ? "아이디는 영문 소문자·숫자·밑줄 4~24자, 비밀번호는 8자 이상으로 입력해 주세요. 기존 Apple 계정과는 별도 계정입니다." : "가입할 때 사용한 아이디와 비밀번호를 입력해 주세요.")
        }
        Button(registering ? "회원가입" : "로그인") {
          let submittedUsername = username
          let submittedPassword = password
          let signup = registering
          password = ""; confirmation = ""
          dismiss()
          Task {
            if signup { await model.signUp(username: submittedUsername, password: submittedPassword) }
            else { await model.signIn(username: submittedUsername, password: submittedPassword) }
          }
        }.disabled(!canSubmit)
        Section { Text("이번 베타는 이메일을 받지 않으며 비밀번호 찾기를 지원하지 않습니다. 아이디와 비밀번호를 안전하게 보관해 주세요.").font(.footnote) }
      }
      .navigationTitle("모여바 계정").navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } } }
    }
  }

  private var canSubmit: Bool {
    model.canSignIn && (try? UsernameAccount.email(for: username)) != nil && !password.isEmpty &&
      (!registering || (password.count >= 8 && password.utf8.count <= 72 && password == confirmation))
  }
}

@MainActor
struct LiveAppShell: View {
  @Bindable var workspace: LiveWorkspace
  let account: AccountSessionModel
  @State private var tab = 0
  @State private var takeover = false
  @AppStorage("moyeoba.tutorial.completed.v1") private var tutorialCompleted = false
  @State private var showingTutorial = false
  @State private var showingDeletion = false
  @State private var showingPrivacy = false
  @State private var confirmingLogout = false
  @State private var changingName = false
  @AppStorage("moyeoba.home.range") private var homeRange = HomeCalendarRange.week.rawValue
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    TabView(selection: $tab) {
      LiveHomeView(workspace: workspace).tabItem { Label("홈", systemImage: "house") }.tag(0)
      LiveGroupsView(workspace: workspace).tabItem { Label("그룹", systemImage: "person.3") }.tag(1).badge(workspace.unreadGroupCount)
      scheduleTab.tabItem { Label("시간표", systemImage: "calendar") }.tag(2)
      NavigationStack {
        Form {
          Section("내 계정") {
            Button { changingName = true } label: {
              LabeledContent("이름 변경", value: workspace.profile.member.displayName)
            }
            if let username = UsernameAccount.username(from: workspace.profile.emailAddress) {
              LabeledContent("아이디", value: username)
            } else if let email = workspace.profile.emailAddress { LabeledContent("이메일", value: email) }
          }
          Section { Text("개인 시간표는 이 기기에만 저장됩니다. 다른 멤버에게는 바쁜 시간만 공유됩니다.") }
          Section("홈 캘린더") {
            Picker("표시 범위", selection: $homeRange) {
              ForEach(HomeCalendarRange.allCases, id: \.rawValue) { Text($0.rawValue).tag($0.rawValue) }
            }
          }
          if let sync = workspace.calendarSync { CalendarSyncSettings(sync: sync, workspace: workspace) }
          Section("도움말") {
            Button("사용 방법 다시 보기") { showingTutorial = true }
              .accessibilityIdentifier("tutorial.replay")
            Button("개인정보 처리 안내") { showingPrivacy = true }
            Text("베타 피드백은 TestFlight의 ‘베타 피드백 보내기’를 이용해 주세요.").font(.footnote)
          }
          Button("로그아웃", role: .destructive) {
            confirmingLogout = true
          }.accessibilityIdentifier("account.logout")
          Button("계정 삭제", role: .destructive) { showingDeletion = true }
            .accessibilityIdentifier("account.delete")
        }.navigationTitle("설정")
      }.tabItem { Label("설정", systemImage: "gearshape") }.tag(3)
    }
    .environment(\.calendar, MoyeobaTime.seoulCalendar())
    .environment(\.timeZone, MoyeobaTime.seoulCalendar().timeZone)
    .task {
      showingTutorial = !tutorialCompleted
      await workspace.refresh(); await workspace.schedules?.synchronize(); await workspace.synchronizeCalendar()
    }
    .fullScreenCover(isPresented: $showingTutorial) {
      MoyeobaTutorialView {
        tutorialCompleted = true; tab = 1; showingTutorial = false
      }
    }
    .sheet(isPresented: $changingName) { DisplayNameEditor(workspace: workspace) }
    .confirmationDialog("로그아웃할까요?", isPresented: $confirmingLogout, titleVisibility: .visible) {
      Button("로그아웃", role: .destructive) { workspace.deactivate(); Task { await account.logout() } }
      Button("취소", role: .cancel) {}
    } message: { Text("시간표는 이 기기에 보관됩니다. Apple 캘린더 자동 반영은 다시 로그인할 때까지 멈춥니다.") }
    .onReceive(NotificationCenter.default.publisher(for: SystemAppleCalendarBusyProvider.storeChangedNotification)) { _ in
      Task { await workspace.synchronizeCalendar() }
    }
    .onChange(of: workspace.schedules?.contentRevision) { _, _ in Task { await workspace.synchronizeCalendar() } }
    .sheet(isPresented: $showingDeletion) { AccountDeletionView(workspace: workspace, account: account) }
    .sheet(isPresented: $showingPrivacy) { PrivacyNoticeView() }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { Task { await workspace.refresh(); await workspace.schedules?.synchronize(); await workspace.synchronizeCalendar() } }
    }
    .onChange(of: tab) { _, value in
      Task { if value == 2 { await workspace.schedules?.synchronize() } else { await workspace.refresh() }; await workspace.synchronizeCalendar() }
    }
    .confirmationDialog("이 기기로 시간표 작성을 변경할까요?", isPresented: $takeover, titleVisibility: .visible) {
      Button("이 기기의 시간표로 변경") { Task { await workspace.schedules?.synchronize(takeover: true) } }
      Button("취소", role: .cancel) {}
    } message: { Text("서버의 바쁜 시간을 이 기기에 저장된 시간표로 교체합니다. 다른 기기의 시간표 원문은 옮겨지지 않으며, 이전 기기에서는 시간표를 수정할 수 없게 됩니다.") }
  }

  @ViewBuilder private var scheduleTab: some View {
    if let repository = workspace.schedules {
      VStack(spacing: 0) {
        if let message = repository.syncState.message {
          VStack(alignment: .leading, spacing: 8) {
            Text(message).font(.footnote)
            if let failure = repository.failure { Text(failure).font(.footnote).foregroundStyle(.red) }
            if repository.syncState == .otherDevice { Button("이 기기에서 작성하기") { takeover = true } }
            else if repository.syncState != .checking { Button("동기화 다시 시도") { Task { await repository.synchronize() } } }
          }.frame(maxWidth: .infinity, alignment: .leading).padding()
        }
        ScheduleTabRoot(accountID: workspace.profile.member.id, repository: repository, clock: workspace.clock,
          isSelected: tab == 2, reloadRevision: repository.contentRevision, editingAllowed: repository.syncState == .synced || repository.syncState == .pending)
      }
    } else {
      ContentUnavailableView("시간표를 열 수 없습니다", systemImage: "calendar.badge.exclamationmark", description: Text(workspace.scheduleStorageError ?? "앱을 다시 실행해 주세요."))
    }
  }
}

@MainActor
private struct LiveHomeView: View {
  @Bindable var workspace: LiveWorkspace
  @State private var selectedDate: Date
  @AppStorage("moyeoba.home.range") private var rangeValue = HomeCalendarRange.week.rawValue
  init(workspace: LiveWorkspace) { self.workspace = workspace; _selectedDate = State(initialValue: workspace.clock.now()) }
  private var range: HomeCalendarRange { HomeCalendarRange(rawValue: rangeValue) ?? .week }
  private var allItems: [HomeAgendaItem] {
    let personal = workspace.personalSchedules.map { HomeAgendaItem(id: "schedule-" + $0.id.uuidString, title: $0.title, start: $0.start, end: $0.end, event: nil) }
    let activities = workspace.events.values.flatMap { $0 }.filter {
      $0.event.lifecycle == .active && $0.participants.contains { $0.id == workspace.profile.member.id }
    }.map { HomeAgendaItem(id: "event-" + $0.id.uuidString, title: $0.event.title, start: $0.event.start, end: $0.event.end, event: $0) }
    return (personal + activities).sorted { $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start }
  }
  private var visible: [HomeAgendaItem] {
    let interval = range.interval(containing: selectedDate, now: workspace.clock.now())
    return allItems.filter { $0.start < interval.end && $0.end > interval.start }
  }
  var body: some View {
    NavigationStack {
      List {
        if range != .today {
          MonthCalendarView(selectedDate: $selectedDate, today: { workspace.clock.now() },
            markedDates: Set(visible.map { MoyeobaTime.seoulCalendar().startOfDay(for: $0.start) }),
            identifier: "live.home.calendar", rollingWeek: range == .week)
          .listRowInsets(EdgeInsets())
        }
        if let message = workspace.errorMessage { LiveErrorRow(message: message) { await workspace.refresh() } }
        Section(range == .today ? "오늘 일정" : MoyeobaDateText.dateIdentifier(selectedDate) + " 일정") {
          let day = range == .today ? workspace.clock.now() : selectedDate
          let selected = visible.filter { CalendarPage.overlapsDay(start: $0.start, end: $0.end, day: day) }
          ForEach(selected) { item in agendaRow(item) }
          if selected.isEmpty { Text("이 날짜에 일정이 없습니다.").foregroundStyle(.secondary) }
        }
        Section(range == .month ? "이번 달 다가오는 일정" : "다가오는 일정") {
          let upcoming = (range == .month ? visible : allItems).filter {
            $0.start >= CalendarPage.adding(.day, value: 1, to: MoyeobaTime.seoulCalendar().startOfDay(for: workspace.clock.now()))
          }
          ForEach(Array(upcoming.prefix(30))) { item in agendaRow(item) }
          if upcoming.isEmpty { Text("다가오는 일정이 없습니다.").foregroundStyle(.secondary) }
        }
        Section("내 그룹") {
          ForEach(workspace.groups) { group in
            NavigationLink { LiveGroupView(workspace: workspace, groupID: group.id) } label: {
              HStack { Text(group.group.name); if workspace.hasUnreadChanges(group) { UnreadGroupDot() } }
            }
          }
          if workspace.groups.isEmpty { Text("그룹 탭에서 모임을 만들거나 초대 코드로 가입해 보세요.").foregroundStyle(.secondary) }
        }
      }.navigationTitle("홈").refreshable { await workspace.refresh(); await workspace.synchronizeCalendar() }
        .onChange(of: rangeValue) { _, _ in selectedDate = workspace.clock.now() }
    }
  }
  @ViewBuilder private func agendaRow(_ item: HomeAgendaItem) -> some View {
    if let event = item.event {
      NavigationLink { LiveEventView(workspace: workspace, groupID: event.event.groupID, eventID: event.id) } label: { LiveEventRow(activity: event) }
    } else {
      VStack(alignment: .leading, spacing: 4) {
        Text(item.title)
        Text(MoyeobaDateText.dateAndTime(item.start) + " – " + MoyeobaDateText.time(item.end)).font(.caption)
        Text("개인 일정 · 시간표에서 수정").font(.caption).foregroundStyle(.secondary)
      }
    }
  }
}

private struct UnreadGroupDot: View {
  var body: some View { Circle().fill(Color.accentColor).frame(width: 7, height: 7).accessibilityLabel("새 변경 사항") }
}

@MainActor
private struct LiveGroupsView: View {
  @Bindable var workspace: LiveWorkspace
  @State private var form: GroupEntryMode?
  var body: some View {
    NavigationStack {
      List {
        if let message = workspace.errorMessage { LiveErrorRow(message: message) { await workspace.refresh() } }
        ForEach(workspace.groups) { group in
          NavigationLink { LiveGroupView(workspace: workspace, groupID: group.id) } label: {
            VStack(alignment: .leading) { HStack { Text(group.group.name); if workspace.hasUnreadChanges(group) { UnreadGroupDot() } }; Text("멤버 \(group.members.count)명").font(.caption).foregroundStyle(.secondary) }
          }
        }
        if !workspace.joinRequests.isEmpty {
          Section("가입 신청") {
            ForEach(workspace.joinRequests) { request in
              VStack(alignment: .leading, spacing: 6) {
                Text(request.group_name)
                Text(request.status == "pending" ? "운영자 승인 대기 중" : "가입 신청이 거절되었습니다.").font(.caption).foregroundStyle(.secondary)
                Button(request.status == "pending" ? "신청 취소" : "닫기", role: .destructive) {
                  Task { let _: EmptyResponseDTO? = try? await workspace.command("cancel_join_request", ["group_id": .uuid(request.group_id)]) }
                }
              }
            }
          }
        }
        if workspace.groups.isEmpty, !workspace.loading {
          Section {
            Text("함께할 모임을 만들어 보세요. 초대받았다면 코드로 바로 가입할 수 있습니다.")
              .foregroundStyle(.secondary)
            Button("그룹 만들기") { form = .create }
            Button("초대 코드로 가입") { form = .join }
          }
        }
      }
      .navigationTitle("그룹")
      .toolbar {
        Menu {
          Button("그룹 만들기") { form = .create }
          Button("코드로 가입") { form = .join }
        } label: { Label("그룹 추가", systemImage: "plus") }.accessibilityIdentifier("live.groups.add")
      }
      .refreshable { await workspace.refresh() }
      .sheet(item: $form) { mode in GroupEntryForm(workspace: workspace, mode: mode) }
    }
  }
}

private enum GroupEntryMode: String, Identifiable { case create, join; var id: String { rawValue } }
@MainActor
private struct GroupEntryForm: View {
  let workspace: LiveWorkspace; let mode: GroupEntryMode
  @State private var value = ""
  @State private var requiresApproval = false
  @State private var key = UUID()
  @State private var saving = false
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    NavigationStack {
      Form {
        TextField(mode == .create ? "그룹 이름" : "초대 코드", text: $value)
          .textInputAutocapitalization(mode == .join ? .characters : .never).autocorrectionDisabled()
          .accessibilityIdentifier("live.group-entry.value")
        if mode == .create { Toggle("가입 시 운영자 승인 필요", isOn: $requiresApproval) }
        if let error { Text(error).foregroundStyle(.red) }
      }.disabled(saving).navigationTitle(mode == .create ? "그룹 만들기" : "코드로 가입")
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() }.disabled(saving) }
          ToolbarItem(placement: .confirmationAction) {
            Button(mode == .create ? "만들기" : "가입") { Task { await submit() } }
              .disabled(saving || value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          }
        }
        .onChange(of: value) { _, _ in key = UUID(); error = nil }
    }.interactiveDismissDisabled(saving)
  }
  private func submit() async {
    saving = true; defer { saving = false }
    do {
      let _: JoinResultDTO = try await workspace.command(mode == .create ? "create_group" : "join_group",
        mode == .create ? ["name": .string(value), "operation_key": .uuid(key), "requires_approval": .bool(requiresApproval)] : ["code": .string(value)])
      dismiss()
    } catch { self.error = LiveError.message(for: error) }
  }
}

@MainActor
private struct LiveGroupView: View {
  @Bindable var workspace: LiveWorkspace
  let groupID: UUID
  @State private var createActivity = false
  @State private var scheduling: LiveSchedulingModel?
  @State private var invitation: InvitationDTO.Invitation?
  @State private var leaving = false
  @State private var requests: [MemberSummary] = []
  @State private var busy = false
  @Environment(\.dismiss) private var dismiss
  private var group: LiveGroup? { workspace.groups.first { $0.id == groupID } }
  private var organizer: Bool { group?.group.role(of: workspace.profile.member.id) == .organizer }
  var body: some View {
    List {
      if let message = workspace.errorMessage { LiveErrorRow(message: message) { await workspace.refreshGroup(groupID) } }
      if let group {
        Section("활동") {
          Button("시간이 정해진 활동 만들기") { createActivity = true }
          Button("함께 가능한 시간 찾기") { scheduling = LiveSchedulingModel(workspace: workspace, group: group) }
            .disabled(workspace.schedules == nil)
          ForEach(workspace.events[groupID] ?? []) { event in
            NavigationLink { LiveEventView(workspace: workspace, groupID: groupID, eventID: event.id) } label: { LiveEventRow(activity: event) }
          }
        }
        Section("진행 중인 조율") {
          ForEach(workspace.sessions[groupID] ?? []) { session in
            if session.session.creatorID == workspace.profile.member.id {
              Button(session.session.title) { scheduling = LiveSchedulingModel(workspace: workspace, group: group, resumed: session) }
            } else { Text(session.session.title).foregroundStyle(.secondary) }
          }
          if (workspace.sessions[groupID] ?? []).isEmpty { Text("진행 중인 조율이 없습니다.").foregroundStyle(.secondary) }
        }
        Section("멤버") {
          ForEach(group.members) { member in
            HStack {
              Text(member.displayName); Spacer()
              let role = group.group.role(of: member.id)
              if organizer {
                Menu(role == .organizer ? "운영자" : "멤버") {
                  Button(role == .organizer ? "멤버로 변경" : "운영자로 지정") {
                    Task { await changeRole(member.id, organizer: role != .organizer) }
                  }
                }
              } else { Text(role == .organizer ? "운영자" : "멤버").foregroundStyle(.secondary) }
            }
          }
        }
        if organizer {
          Section("가입 승인") {
            Toggle("운영자 승인 필요", isOn: Binding(get: { group.requiresApproval }, set: { enabled in
              Task {
                let _: GroupDTO? = try? await workspace.command("set_group_approval", ["group_id": .uuid(groupID), "requires_approval": .bool(enabled)], groupID: groupID)
              }
            }))
            Text("코드가 있어도 승인 전에는 그룹에 접근할 수 없습니다. 설정을 꺼도 기존 신청은 직접 처리해 주세요.").font(.caption).foregroundStyle(.secondary)
            ForEach(requests) { member in
              HStack {
                Text(member.displayName); Spacer()
                Button("승인") { Task { await reviewJoin(member.id, approve: true) } }.buttonStyle(.bordered)
                Button("거절", role: .destructive) { Task { await reviewJoin(member.id, approve: false) } }.buttonStyle(.bordered)
              }
            }
          }
          Section("초대 코드") {
            if let invitation {
              Text(invitation.code).font(.title3.monospaced()).textSelection(.enabled)
              Text("만료: \(MoyeobaDateText.dateAndTime(Date(timeIntervalSince1970: invitation.expires_at)))").font(.caption)
              ShareLink("코드 공유", item: invitation.code)
              Button("코드 폐기", role: .destructive) { Task { await invite("revoke") } }
            } else { Text("유효한 초대 코드가 없습니다.").foregroundStyle(.secondary) }
            Button("새 코드 발급") { Task { await invite("regenerate") } }
          }
        }
        Button("그룹 나가기", role: .destructive) { leaving = true }
      } else { Text("이 그룹에 접근할 수 없습니다.") }
    }
    .disabled(busy)
    .navigationTitle(group?.group.name ?? "그룹")
    .task { await reload() }
    .refreshable { await reload() }
    .onDisappear { workspace.markGroupRead(groupID) }
    .sheet(isPresented: $createActivity) { LiveActivityForm(workspace: workspace, groupID: groupID) }
    .sheet(isPresented: Binding(get: { scheduling != nil }, set: { if !$0 { scheduling = nil } })) {
      if let scheduling { LiveSchedulingView(model: scheduling) }
    }
    .confirmationDialog("그룹에서 나갈까요?", isPresented: $leaving, titleVisibility: .visible) {
      Button("그룹 나가기", role: .destructive) { Task { await leave() } }
    } message: { Text("앞으로의 활동 참여는 취소됩니다. 종료된 활동의 참여 기록은 남습니다.") }
  }
  private func reload() async {
    await workspace.refreshGroup(groupID)
    if organizer {
      await invite("read")
      do { let response: GroupJoinRequestsDTO = try await workspace.api.request("group_join_requests", ["group_id": .uuid(groupID)]); requests = try response.requests.map { try $0.domain() } }
      catch { workspace.errorMessage = LiveError.message(for: error) }
    }
    workspace.markGroupRead(groupID)
  }
  private func reviewJoin(_ id: UUID, approve: Bool) async {
    busy = true
    do {
      let _: GroupDTO = try await workspace.command("review_group_join", ["group_id": .uuid(groupID), "account_id": .uuid(id), "approve": .bool(approve)], groupID: groupID)
      requests.removeAll { $0.id == id }
    } catch { workspace.errorMessage = LiveError.message(for: error) }
    busy = false
  }
  private func invite(_ action: String) async {
    busy = true; defer { busy = false }
    do { let response: InvitationDTO = try await workspace.api.request("group_invitation", ["group_id": .uuid(groupID), "action": .string(action)]); invitation = response.invitation }
    catch { workspace.errorMessage = LiveError.message(for: error) }
  }
  private func changeRole(_ id: UUID, organizer: Bool) async {
    busy = true; defer { busy = false }
    let _: GroupDTO? = try? await workspace.command("set_group_role", ["group_id": .uuid(groupID), "member_id": .uuid(id), "role": .string(organizer ? "organizer" : "member")], groupID: groupID)
  }
  private func leave() async {
    busy = true; defer { busy = false }
    do { let _: EmptyResponseDTO = try await workspace.command("leave_group", ["group_id": .uuid(groupID)]); dismiss() }
    catch { /* workspace displays the actionable command error */ }
  }
}

private struct LiveEventRow: View {
  let activity: LiveEvent
  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(activity.event.title)
      if activity.seriesID != nil { Label("정기 활동", systemImage: "repeat").font(.caption).foregroundStyle(.secondary) }
      Text(MoyeobaDateText.dateAndTime(activity.event.start)).font(.caption)
      Text(activity.event.lifecycle == .cancelled ? "취소됨" : "참여 \(activity.participants.count)명").font(.caption).foregroundStyle(.secondary)
    }
  }
}

@MainActor
private struct LiveEventView: View {
  @Bindable var workspace: LiveWorkspace
  let groupID: UUID; let eventID: UUID
  @State private var editing = false
  @State private var cancel = false
  @State private var busy = false
  @State private var scheduling: LiveSchedulingModel?
  private var activity: LiveEvent? { workspace.events[groupID]?.first { $0.id == eventID } }
  var body: some View {
    List {
      if let message = workspace.errorMessage { LiveErrorRow(message: message) { await workspace.refreshGroup(groupID) } }
      if let activity {
        Section {
          Text(activity.event.title).font(.headline)
          Text(MoyeobaDateText.dateAndTime(activity.event.start))
          Text("종료 \(MoyeobaDateText.time(activity.event.end))")
          if let location = activity.event.location { Label(location, systemImage: "mappin") }
          LabeledContent("만든 사람", value: activity.creator.displayName)
        }
        Section("참여자 \(activity.participants.count)명") { ForEach(activity.participants) { Text($0.displayName) } }
        if activity.event.lifecycle == .active, activity.event.start > workspace.clock.now() {
          let attending = activity.participants.contains { $0.id == workspace.profile.member.id }
          Button(attending ? "참여 취소" : "참여하기") { Task { await participation(!attending) } }
            .accessibilityIdentifier("live.event.participation")
          if activity.event.creatorID == workspace.profile.member.id {
            Button("제목·장소 수정") { editing = true }
            if let group = workspace.groups.first(where: { $0.id == groupID }) {
              Button("시간 다시 조율") { scheduling = LiveSchedulingModel(workspace: workspace, group: group, event: activity) }
                .disabled(activity.participants.isEmpty || workspace.schedules == nil)
            }
          }
        }
        if activity.event.creatorID == workspace.profile.member.id, activity.event.lifecycle == .active, activity.event.end > workspace.clock.now() {
          Button("활동 취소", role: .destructive) { cancel = true }
        }
        if activity.event.lifecycle == .cancelled { Text("취소된 활동입니다.").foregroundStyle(.secondary) }
      } else { Text("활동을 불러올 수 없습니다.") }
    }.disabled(busy).navigationTitle("활동")
      .task { await workspace.refreshGroup(groupID) }.refreshable { await workspace.refreshGroup(groupID) }
      .sheet(isPresented: $editing) { if let activity { LiveActivityForm(workspace: workspace, groupID: groupID, editing: activity) } }
      .sheet(isPresented: Binding(get: { scheduling != nil }, set: { if !$0 { scheduling = nil } })) { if let scheduling { LiveSchedulingView(model: scheduling) } }
      .confirmationDialog("활동을 취소할까요?", isPresented: $cancel, titleVisibility: .visible) {
        Button("이번 활동만 취소", role: .destructive) { Task { await cancelActivity() } }
        if activity?.seriesID != nil {
          Button("이번 주의 정기 활동 취소", role: .destructive) { Task { await cancelSeries("week") } }
          Button("앞으로의 정기 활동 전부 취소", role: .destructive) { Task { await cancelSeries("all") } }
        }
      }
  }
  private func cancelSeries(_ scope: String) async {
    busy = true; defer { busy = false }
    let _: EmptyResponseDTO? = try? await workspace.command("cancel_event_series", ["event_id": .uuid(eventID), "scope": .string(scope)], groupID: groupID)
  }
  private func participation(_ attending: Bool) async {
    busy = true; defer { busy = false }
    let _: EventDTO? = try? await workspace.command("set_participation", ["event_id": .uuid(eventID), "attending": .bool(attending)], groupID: groupID)
  }
  private func cancelActivity() async {
    busy = true; defer { busy = false }
    let _: EventDTO? = try? await workspace.command("cancel_event", ["event_id": .uuid(eventID)], groupID: groupID)
  }
}

@MainActor
private struct LiveActivityForm: View {
  let workspace: LiveWorkspace; let groupID: UUID; let editing: LiveEvent?
  @State private var draft: ActivityCreationDraft
  @State private var key = UUID()
  @State private var saving = false
  @State private var error: String?
  @State private var repeating = false
  @State private var weekdays: Set<Int> = []
  @State private var repeatUntil: Date = .distantPast
  @Environment(\.dismiss) private var dismiss
  init(workspace: LiveWorkspace, groupID: UUID, editing: LiveEvent? = nil) {
    self.workspace = workspace; self.groupID = groupID; self.editing = editing
    let start = editing?.event.start ?? EventSchedulingScopeMaterializer().ceilTo30Minutes(workspace.clock.now().addingTimeInterval(1800))
    _draft = State(initialValue: .init(title: editing?.event.title ?? "", groupID: groupID, start: start,
      end: editing?.event.end ?? start.addingTimeInterval(3600), location: editing?.event.location ?? ""))
  }
  var body: some View {
    NavigationStack {
      Form {
        TextField("활동 이름", text: $draft.title).accessibilityIdentifier("live.activity.title")
        TextField("장소 (선택)", text: $draft.location)
        if editing == nil {
          DatePicker("시작", selection: Binding(get: { draft.start }, set: { value in
            draft.start = value; draft.end = value.addingTimeInterval(3600)
          }))
          DatePicker("종료", selection: $draft.end)
          Text("시작을 바꾸면 종료를 1시간 뒤로 맞춥니다. 종료 시간을 조정한 뒤 저장해 주세요.").font(.caption).foregroundStyle(.secondary)
          Section("정기 활동") {
            Toggle("매주 반복", isOn: $repeating)
            if repeating {
              DatePicker("반복 종료일", selection: $repeatUntil, in: draft.start..., displayedComponents: .date)
              ForEach(Array(zip([2,3,4,5,6,7,1], CalendarPage.weekdays)), id: \.0) { day, name in
                Toggle(name + "요일", isOn: Binding(get: { weekdays.contains(day) }, set: { enabled in
                  if enabled { weekdays.insert(day) } else { weekdays.remove(day) }
                }))
              }
              Text("선택한 기간의 회차를 한 번에 만듭니다. 참여 여부는 회차별로 정할 수 있습니다.").font(.caption).foregroundStyle(.secondary)
            }
          }
        }
        if let error { Text(error).foregroundStyle(.red) }
      }.disabled(saving).navigationTitle(editing == nil ? "활동 만들기" : "활동 수정")
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() }.disabled(saving) }
          ToolbarItem(placement: .confirmationAction) { Button("저장") { Task { await save() } }.disabled(saving || draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
        }
        .onChange(of: repeating) { _, enabled in
          if enabled { weekdays = [MoyeobaTime.seoulCalendar().component(.weekday, from: draft.start)]; repeatUntil = CalendarPage.adding(.day, value: 83, to: draft.start) }
          key = UUID()
        }
        .onChange(of: weekdays) { _, _ in key = UUID() }
        .onChange(of: repeatUntil) { _, _ in key = UUID() }
        .onChange(of: draft) { _, _ in key = UUID(); error = nil }
    }.interactiveDismissDisabled(saving)
      .environment(\.calendar, MoyeobaTime.seoulCalendar()).environment(\.timeZone, MoyeobaTime.seoulCalendar().timeZone)
  }
  private func save() async {
    saving = true; defer { saving = false }
    let location = draft.location.trimmingCharacters(in: .whitespacesAndNewlines)
    var payload: [String: APIValue] = ["title": .string(draft.title), "location": .text(location.isEmpty ? nil : location)]
    if let editing { payload["event_id"] = .uuid(editing.id); payload["revision"] = .integer(editing.revision) }
    else { payload["group_id"] = .uuid(groupID); payload["operation_key"] = .uuid(key); payload["start"] = .date(draft.start); payload["end"] = .date(draft.end) }
    do {
      if editing == nil, repeating {
        let repeatDraft = ScheduleFormDraft(title: draft.title, start: draft.start, end: draft.end, repeatUntil: repeatUntil, weekdays: weekdays)
        let occurrences = try repeatDraft.repeatedInputs()
        payload.removeValue(forKey: "start"); payload.removeValue(forKey: "end")
        payload["occurrences"] = .array(occurrences.map { .object(["start": .date($0.start), "end": .date($0.end)]) })
        let _: EventSeriesDTO = try await workspace.command("create_event_series", payload, groupID: groupID)
      } else { let _: EventDTO = try await workspace.command(editing == nil ? "create_event" : "update_event_details", payload, groupID: groupID) }
      dismiss()
    } catch let validation as ScheduleFormValidationError { self.error = validation.message }
    catch { self.error = LiveError.message(for: error) }
  }
}

@MainActor
struct LiveErrorRow: View {
  let message: String
  let retry: () async -> Void
  var body: some View {
    VStack(alignment: .leading, spacing: 8) { Text(message).foregroundStyle(.red); Button("다시 불러오기") { Task { await retry() } } }
  }
}

@MainActor
struct MoyeobaTutorialView: View {
  let finish: () -> Void
  @State private var page = 0
  private let pages = [
    ("person.3", "그룹으로 모이세요", "그룹을 만들거나 초대 코드로 가입합니다."),
    ("person.crop.circle.badge.checkmark", "활동에 참여하세요", "시간이 정해진 활동은 바로 만들고 참여할 수 있습니다."),
    ("calendar", "시간을 함께 맞추세요", "조율이 필요하면 시간표를 등록하고 함께 가능한 시간을 추천받으세요. 시간표는 나중에 입력해도 됩니다.")
  ]
  var body: some View {
    NavigationStack {
      VStack(spacing: 24) {
        TabView(selection: $page) {
          ForEach(pages.indices, id: \.self) { index in
            ScrollView {
              VStack(spacing: 24) {
                Image(systemName: pages[index].0).font(.system(size: 64)).foregroundStyle(.tint).accessibilityHidden(true)
                Text(pages[index].1).font(.title.bold())
                Text(pages[index].2).font(.body).foregroundStyle(.secondary)
              }.multilineTextAlignment(.center).padding(32).frame(maxWidth: .infinity)
            }.tag(index)
          }
        }.tabViewStyle(.page(indexDisplayMode: .never))
        Text("\(page + 1) / \(pages.count)").font(.caption).foregroundStyle(.secondary)
        Button(page == pages.count - 1 ? "그룹 만들기 / 코드로 가입" : "다음") {
          if page == pages.count - 1 { finish() } else { withAnimation { page += 1 } }
        }
        .buttonStyle(.borderedProminent).controlSize(.large)
        .accessibilityIdentifier("tutorial.next")
      }
      .padding(.bottom, 32)
      .navigationTitle("모여바 시작하기").navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .topBarTrailing) {
        Button("건너뛰기", action: finish).accessibilityIdentifier("tutorial.skip")
      } }
    }.interactiveDismissDisabled()
  }
}

@MainActor
private struct AccountDeletionView: View {
  let workspace: LiveWorkspace
  let account: AccountSessionModel
  @Environment(\.dismiss) private var dismiss
  @State private var nonce: AppleLoginNonce?
  @State private var authorizationCode: String?
  @State private var confirming = false
  @State private var deleting = false
  @State private var localCleared = false
  @State private var message: String?

  var body: some View {
    NavigationStack {
      Form {
        Section("삭제되는 정보") {
          Text("계정·프로필·바쁜 시간·참여 기록과 내가 작성한 활동·조율이 삭제됩니다. 이 기기의 개인 시간표도 먼저 삭제되며 복구할 수 없습니다.")
          Text("다른 멤버가 있는 그룹은 남습니다. 내가 만든 그룹의 이름은 ‘모임’으로 바뀌고, 마지막 운영자라면 남은 멤버에게 운영권을 넘깁니다. 관련 초대 코드는 폐기됩니다.")
          Text("다른 기기에 저장한 시간표는 그 기기에서 앱을 삭제해 정리해 주세요. 연결한 전용 Apple 캘린더도 삭제합니다. 캘린더 권한을 철회했다면 남은 사본은 Apple 캘린더에서 직접 삭제해 주세요. 모델 개선용으로 데이터를 보관하지 않습니다.")
        }
        if account.requiresAppleRevocation { Section {
          Text("같은 Apple 계정으로 본인을 확인한 뒤 삭제를 확정합니다.")
          SignInWithAppleButton(.continue) { request in
            do {
              let value = try AppleLoginNonce.make(); nonce = value
              request.nonce = value.hash
            } catch { message = LiveError.message(for: error) }
          } onCompletion: { result in
            switch result {
            case .success(let authorization):
              guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                let code = credential.authorizationCode, let value = String(data: code, encoding: .utf8), nonce != nil
              else { message = "Apple 계정 확인을 다시 진행해 주세요."; return }
              authorizationCode = value; confirming = true
            case .failure(let error):
              nonce = nil
              if (error as? ASAuthorizationError)?.code != .canceled { message = "Apple 계정 확인을 완료하지 못했습니다." }
            }
          }.frame(height: 44).accessibilityIdentifier("account.delete-verify")
        } } else {
          Section {
            Text("현재 로그인한 모여바 계정과 데이터를 삭제합니다.")
            Button("계정 삭제", role: .destructive) { confirming = true }
              .accessibilityIdentifier("account.delete-confirm")
          }
        }
        if deleting { ProgressView("계정을 삭제하고 있습니다") }
        if let message {
          Section {
            Text(message).foregroundStyle(.red)
            if localCleared { Text("이 기기의 시간표는 이미 삭제되었습니다. 서버 계정 삭제는 아직 완료 여부를 확인하지 못했습니다.") }
          }
        }
      }
      .disabled(deleting)
      .navigationTitle("계정 삭제").navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .cancellationAction) {
        Button(localCleared ? "로그아웃" : "닫기") {
          if localCleared { Task { await account.logout() } } else { dismiss() }
        }.disabled(deleting)
      } }
      .confirmationDialog("계정과 데이터를 삭제할까요?", isPresented: $confirming, titleVisibility: .visible) {
        Button("영구 삭제", role: .destructive) { Task { await removeAccount() } }
        Button("취소", role: .cancel) { authorizationCode = nil; nonce = nil }
      } message: { Text("작성한 활동과 참여 기록이 다른 멤버에게도 사라집니다. 이 작업은 되돌릴 수 없습니다.") }
    }.interactiveDismissDisabled(deleting)
  }

  private func removeAccount() async {
    guard !deleting,
      account.accountID == workspace.profile.member.id else { return }
    var input: [String: APIValue] = [:]
    if account.requiresAppleRevocation {
      guard let authorizationCode, let nonce else { return }
      input = ["authorization_code": .string(authorizationCode), "nonce": .string(nonce.raw)]
    }
    deleting = true; message = nil
    defer { deleting = false; self.authorizationCode = nil; self.nonce = nil }
    do {
      guard let schedules = workspace.schedules else { throw LiveError.storage }
      try await workspace.calendarSync?.removeAccountCalendar(); try schedules.clearForAccountDeletion(); workspace.clearPreferences(); localCleared = true
      let _: EmptyResponseDTO = try await workspace.api.request("delete_account", input)
      workspace.deactivate()
      await account.logout()
    } catch { message = LiveError.message(for: error) }
  }
}

private struct PrivacyNoticeView: View {
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    NavigationStack {
      List {
        Section("베타 데이터 처리 안내") {
          Text("모여바 아이디 또는 Apple 계정 식별자·모임에서 사용할 이름과 그룹·활동·참여·조율 정보를 서버에 저장합니다. 자체 계정의 비밀번호는 Supabase Auth가 해시로 보관합니다. Apple이 제공한 이메일은 다른 멤버에게 공개하지 않습니다.")
          Text("개인 시간표 원문은 기기에 저장하고, 조율을 위해 바쁜 시간과 작성 기기 식별자만 서버에 게시합니다. Apple 캘린더 자동 반영을 켜면 전용 캘린더의 개인 일정 제목·시간이 양방향으로 반영됩니다. 참여한 그룹 활동도 Apple 캘린더에 표시됩니다. 원문은 기기와 선택한 캘린더 계정에 보관하고 조율용 바쁜 시간만 서버에 게시합니다.")
        }
        Section("사용 목적") {
          Text("로그인, 그룹과 활동 공유, 일정 추천에만 사용합니다. 이번 베타에는 모델 개선용 수집·광고 추적·행동 분석 SDK·A/B 테스트가 없습니다.")
          Text("TestFlight가 제공하는 설치·사용·충돌 정보와 직접 보내주신 피드백은 베타 오류 수정과 사용성 확인에 사용합니다.")
        }
        Section("삭제") {
          Text("설정의 계정 삭제에서 본인 계정·프로필·바쁜 시간·참여 정보·작성한 활동과 조율을 삭제할 수 있습니다. 다른 멤버의 활동은 유지됩니다. 현재 기기 시간표도 삭제하며, 다른 기기의 원문은 해당 기기에서 앱을 삭제해 정리합니다.")
        }
        Section("문의 · 개인정보처리방침") {
          Text("운영자: 이도향")
          Link("itsleedh@naver.com", destination: URL(string: "mailto:itsleedh@naver.com")!)
          Link("개인정보처리방침 보기", destination: URL(string: "https://moyeoba-beta-privacy.flourishingtulip.chatgpt.site")!)
          Text("사용 중 불편한 점은 이메일 또는 TestFlight의 ‘베타 피드백 보내기’로 알려 주세요.")
        }
      }
      .navigationTitle("개인정보 처리 안내").navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .confirmationAction) { Button("닫기") { dismiss() } } }
    }
  }
}

@MainActor
private struct DisplayNameEditor: View {
  let workspace: LiveWorkspace
  @Environment(\.dismiss) private var dismiss
  @State private var name = ""
  @State private var saving = false
  @State private var error: String?
  var body: some View {
    NavigationStack {
      Form {
        TextField("이름", text: $name)
        if let error { Text(error).foregroundStyle(.red) }
      }.navigationTitle("이름 변경").disabled(saving)
        .onAppear { name = workspace.profile.member.displayName }
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() }.disabled(saving) }
          ToolbarItem(placement: .confirmationAction) {
            Button("저장") {
              saving = true
              Task { do { try await workspace.updateName(name); dismiss() } catch { self.error = LiveError.message(for: error) }; saving = false }
            }.disabled(saving || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.count > 80)
          }
        }
    }.interactiveDismissDisabled(saving)
  }
}
