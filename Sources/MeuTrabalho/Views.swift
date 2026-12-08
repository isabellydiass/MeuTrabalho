import SwiftUI
import AppKit
import UniformTypeIdentifiers
import MeuTrabalhoCore

struct AppRootView: View {
    @EnvironmentObject var model: AppModel
    @State private var presentedCard: WorkCard?
    @State private var projectDialog: ProjectDialog?
    @State private var columnDialog: ColumnDialog?
    @State private var confirmation: ViewConfirmation?
    @FocusState private var searchFocused: Bool

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 190, ideal: 230, max: 310)
        } detail: {
            VStack(spacing: 0) {
                if model.editingCardID == nil { WorkErrorBanner().padding(.horizontal, 24).padding(.top, model.errorMessage == nil ? 0 : 12) }
                workspace
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationSplitViewStyle(.balanced)
        .navigationTitle(windowTitle)
        .frame(minWidth: 900, minHeight: 580)
        .tint(.green)
        .toolbar { toolbar }
        .sheet(item: $presentedCard, onDismiss: { model.closeCard() }) { card in
            CardEditor(card: card) { presentedCard = nil }
                .environmentObject(model)
        }
        .sheet(item: $projectDialog) { dialog in
            NameEntrySheet(
                title: dialog.project == nil ? "Novo projeto" : "Renomear projeto",
                message: dialog.project == nil ? "Agrupe suas tarefas em um espaço de trabalho." : "Escolha um nome fácil de reconhecer.",
                initialName: dialog.project?.name ?? "",
                actionTitle: dialog.project == nil ? "Criar projeto" : "Salvar"
            ) { name in
                if let project = dialog.project { return model.renameProject(id: project.id, name: name) }
                return model.createProject(name: name) != nil
            }.environmentObject(model)
        }
        .sheet(item: $columnDialog) { dialog in
            ColumnEntrySheet(projectID: dialog.projectID, existing: dialog.column).environmentObject(model)
        }
        .workConfirmation($confirmation)
        .onChange(of: model.editingCardID) { _, id in
            if id == nil { presentedCard = nil }
            else if let card = model.detail?.card, card.id == id { presentedCard = card }
        }
        .onChange(of: model.selection) { _, _ in model.searchText = "" }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("MeuTrabalhoFocusSearch"))) { _ in searchFocused = true }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("MeuTrabalhoNewProject"))) { _ in
            if model.editingCardID == nil { projectDialog = ProjectDialog(project: nil) }
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            List(selection: $model.selection) {
                Section("Projetos") {
                    ForEach(model.snapshot.projects) { project in
                        Label(project.name, systemImage: "folder")
                            .tag(SidebarItem.project(project.id))
                            .contextMenu {
                                Button("Renomear projeto") { projectDialog = ProjectDialog(project: project) }
                                Divider()
                                Button("Excluir projeto…", role: .destructive) { confirmProjectDeletion(project) }
                            }
                    }
                }
                Section {
                    Label("Arquivadas", systemImage: "archivebox").tag(SidebarItem.archive)
                }
            }
            .listStyle(.sidebar)
            Divider()
            HStack {
                Button { projectDialog = ProjectDialog(project: nil) } label: { Label("Novo projeto", systemImage: "plus") }
                    .buttonStyle(.borderless)
                Spacer()
                Button { model.showDataFolder() } label: { Image(systemName: "folder.badge.gearshape") }
                    .buttonStyle(.borderless).help("Abrir pasta de dados").accessibilityLabel("Abrir pasta de dados")
            }.padding(12)
        }
    }

    @ViewBuilder private var workspace: some View {
        if let error = model.startupError {
            ContentUnavailableView {
                Label("Não foi possível abrir seus dados", systemImage: "externaldrive.badge.exclamationmark")
            } description: { Text(error) } actions: { Button("Abrir pasta de dados") { model.showDataFolder() } }
        } else if model.snapshot.projects.isEmpty {
            ContentUnavailableView {
                Label("Seu trabalho começa aqui", systemImage: "rectangle.3.group")
            } description: { Text("Crie um projeto para organizar tarefas, ideias e próximos passos.") }
            actions: { Button("Criar projeto") { projectDialog = ProjectDialog(project: nil) }.buttonStyle(.borderedProminent) }
        } else if model.selection == .archive || model.isSearching {
            TaskResultsView(archived: model.selection == .archive)
        } else if let project = model.selectedProject {
            KanbanBoardView(project: project) { column in columnDialog = ColumnDialog(projectID: project.id, column: column) }
        } else {
            ContentUnavailableView("Selecione um projeto", systemImage: "sidebar.left", description: Text("Seus projetos ficam na barra lateral."))
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .automatic) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Buscar tarefas", text: $model.searchText).textFieldStyle(.plain).focused($searchFocused)
                if !model.searchText.isEmpty {
                    Button { model.searchText = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain).accessibilityLabel("Limpar busca")
                }
            }.padding(.horizontal, 9).padding(.vertical, 6)
                .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 7))
                .frame(width: 220)
                .accessibilityLabel("Buscar tarefas")
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                if let project = model.selectedProject { _ = model.createCard(projectID: project.id, columnID: nil) }
            } label: { Label("Nova tarefa", systemImage: "plus") }
            .disabled(model.selectedProject == nil || model.editingCardID != nil || model.startupError != nil)
            .help("Criar uma tarefa no projeto selecionado")
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button("Novo projeto…") { projectDialog = ProjectDialog(project: nil) }
                if let project = model.selectedProject {
                    Button("Nova coluna…") { columnDialog = ColumnDialog(projectID: project.id, column: nil) }
                    Button("Renomear projeto…") { projectDialog = ProjectDialog(project: project) }
                    Divider()
                    Button("Excluir projeto…", role: .destructive) { confirmProjectDeletion(project) }
                }
                Divider()
                Button("Abrir pasta de dados") { model.showDataFolder() }
            } label: { Image(systemName: "ellipsis.circle") }.help("Opções do projeto").accessibilityLabel("Opções do projeto")
        }
    }

    private var windowTitle: String {
        if model.selection == .archive { return "Arquivadas" }
        if model.isSearching { return "Busca" }
        return model.selectedProject?.name ?? "Meu Trabalho"
    }

    private func confirmProjectDeletion(_ project: WorkProject) {
        let count = model.snapshot.cards.filter { $0.projectID == project.id }.count
        confirmation = ViewConfirmation(title: "Excluir “\(project.name)”?", message: "O projeto e suas \(count) tarefa(s), incluindo arquivadas, comentários e imagens, serão excluídos permanentemente.", actionTitle: "Excluir projeto") {
            _ = model.deleteProject(id: project.id)
        }
    }
}

private struct ProjectDialog: Identifiable { let id = UUID(); let project: WorkProject? }
private struct ColumnDialog: Identifiable { let id = UUID(); let projectID: String; let column: WorkColumn? }

struct KanbanBoardView: View {
    @EnvironmentObject var model: AppModel
    let project: WorkProject
    let editColumn: (WorkColumn?) -> Void
    @State private var confirmation: ViewConfirmation?

    var body: some View {
        GeometryReader { geometry in
          ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 16) {
                ForEach(model.columns(for: project.id)) { column in
                    KanbanColumnView(column: column, edit: { editColumn(column) }, reorder: { direction in reorder(column, direction: direction) }, remove: { confirmDeletion(column) })
                }
                Button { editColumn(nil) } label: {
                    Label("Nova coluna", systemImage: "plus").frame(width: 180, height: 44)
                }.buttonStyle(.borderless).foregroundStyle(.secondary).padding(.top, 5)
            }
            .frame(height: max(320, geometry.size.height - 48))
            .padding(24)
          }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .workConfirmation($confirmation)
    }

    private func reorder(_ column: WorkColumn, direction: Int) {
        var ids = model.columns(for: project.id).map(\.id)
        guard let index = ids.firstIndex(of: column.id), ids.indices.contains(index + direction) else { return }
        ids.swapAt(index, index + direction)
        _ = model.reorderColumns(projectID: project.id, orderedIDs: ids)
    }

    private func confirmDeletion(_ column: WorkColumn) {
        confirmation = ViewConfirmation(title: "Excluir coluna?", message: "“\(column.name)” só pode ser excluída se estiver vazia, inclusive sem tarefas arquivadas. A última coluna do projeto será preservada.", actionTitle: "Excluir coluna") { _ = model.deleteColumn(id: column.id) }
    }
}

private struct KanbanColumnView: View {
    @EnvironmentObject var model: AppModel
    let column: WorkColumn
    let edit: () -> Void
    let reorder: (Int) -> Void
    let remove: () -> Void
    @State private var targeted = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView(.vertical) {
                LazyVStack(spacing: 12) {
                    ForEach(model.cards(in: column.id)) { card in
                        TaskCardTile(card: card)
                            .dropDestination(for: String.self) { ids, _ in move(ids, before: card.id) }
                    }
                    if model.cards(in: column.id).isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: column.isCompleted ? "checkmark.circle" : "tray")
                            Text("Nenhuma tarefa").font(.callout)
                        }.foregroundStyle(.tertiary).frame(maxWidth: .infinity).padding(.vertical, 28)
                    }
                    Button { _ = model.createCard(projectID: column.projectID, columnID: column.id) } label: {
                        Label("Adicionar tarefa", systemImage: "plus")
                            .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.bordered)
                    .padding(.top, 4)
                    Color.clear.frame(height: 20).contentShape(Rectangle())
                }.padding(12)
            }
            .contentShape(Rectangle())
            .dropDestination(for: String.self) { ids, _ in move(ids, before: nil) } isTargeted: { targeted = $0 }
        }
        .frame(width: 280)
        .frame(maxHeight: .infinity)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12)
            .stroke(targeted ? Color.green : Color.primary.opacity(0.08), lineWidth: targeted ? 2 : 1)
            .allowsHitTesting(false))
    }

    private var header: some View {
        HStack(spacing: 8) {
            if column.isCompleted { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
            Text(column.name).font(.headline).lineLimit(2)
            Text("\(model.cards(in: column.id).count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Menu {
                Button("Editar coluna…", action: edit)
                Button("Mover para a esquerda") { reorder(-1) }
                    .disabled(model.columns(for: column.projectID).first?.id == column.id)
                Button("Mover para a direita") { reorder(1) }
                    .disabled(model.columns(for: column.projectID).last?.id == column.id)
                Divider()
                Button("Excluir coluna…", role: .destructive, action: remove)
            } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).frame(width: 22)
                .accessibilityLabel("Opções da coluna \(column.name)")
        }.padding(14)
    }

    private func move(_ ids: [String], before: String?) -> Bool {
        guard let id = ids.first, let card = model.snapshot.cards.first(where: { $0.id == id }),
              card.projectID == column.projectID, !card.isArchived else { return false }
        if id == before { return true }
        return model.moveCard(id: id, toColumnID: column.id, beforeCardID: before)
    }

}

struct TaskCardTile: View {
    @EnvironmentObject var model: AppModel
    let card: WorkCard

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(card.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.primary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            if !card.labels.isEmpty { CardLabels(labels: card.labels) }
            HStack(spacing: 8) {
                if let due = card.dueDate {
                    Label(due.formatted(date: .abbreviated, time: .omitted), systemImage: "calendar")
                        .foregroundStyle(model.isOverdue(card) ? Color.red : Color.secondary)
                }
                Spacer(minLength: 0)
                if !card.body.isEmpty { Image(systemName: "text.alignleft").help("Possui descrição") }
            }.font(.caption)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.08)))
        .contentShape(Rectangle())
        .onTapGesture { model.openCard(card.id) }
        .focusable()
        .onKeyPress(.return) { model.openCard(card.id); return .handled }
        .onKeyPress(.space) { model.openCard(card.id); return .handled }
        .draggable(card.id)
        .contextMenu {
            Menu("Mover para") {
                ForEach(model.columns(for: card.projectID)) { destination in
                    Button {
                        _ = model.moveCard(id: card.id, toColumnID: destination.id, beforeCardID: nil)
                    } label: {
                        if destination.id == card.columnID {
                            Label(destination.name, systemImage: "checkmark")
                        } else {
                            Text(destination.name)
                        }
                    }.disabled(destination.id == card.columnID)
                }
            }
            Divider()
            Button("Arquivar tarefa") { _ = model.archiveCard(id: card.id, archived: true) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(card.title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.openCard(card.id) }
    }
}

struct CardLabels: View {
    let labels: [String]
    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(labels.prefix(3).enumerated()), id: \.offset) { _, label in
                Text(label).font(.caption2).lineLimit(1).padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Color.green.opacity(0.1), in: Capsule()).foregroundStyle(.secondary)
            }
            if labels.count > 3 { Text("+\(labels.count - 3)").font(.caption2).foregroundStyle(.secondary) }
        }
    }
}

struct TaskResultsView: View {
    @EnvironmentObject var model: AppModel
    let archived: Bool
    @State private var confirmation: ViewConfirmation?

    var body: some View {
        Group {
            if model.visibleCards.isEmpty {
                ContentUnavailableView(archived ? "Nenhuma tarefa arquivada" : "Nenhum resultado", systemImage: archived ? "archivebox" : "magnifyingglass", description: Text(archived ? "As tarefas que você arquivar aparecerão aqui." : "Tente outro título, descrição ou etiqueta."))
            } else {
                List(model.visibleCards) { card in resultRow(card) }
                    .listStyle(.inset)
            }
        }.workConfirmation($confirmation)
    }

    private func resultRow(_ card: WorkCard) -> some View {
        HStack(spacing: 14) {
            Button { model.openCard(card.id) } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(card.title).font(.headline).foregroundStyle(.primary)
                    Text("\(model.projectName(for: card))  ›  \(model.columnName(for: card))").font(.caption).foregroundStyle(.secondary)
                    if !card.labels.isEmpty { CardLabels(labels: card.labels) }
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if let due = card.dueDate { Text(due.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(model.isOverdue(card) ? Color.red : Color.secondary) }
            if archived {
                Button("Restaurar") { _ = model.archiveCard(id: card.id, archived: false) }
                Button(role: .destructive) { confirmDeletion(card) } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless).help("Excluir definitivamente").accessibilityLabel("Excluir \(card.title)")
            }
        }.padding(.vertical, 8)
    }

    private func confirmDeletion(_ card: WorkCard) {
        confirmation = ViewConfirmation(title: "Excluir tarefa definitivamente?", message: "“\(card.title)” e seu checklist, comentários e imagens serão removidos permanentemente.", actionTitle: "Excluir tarefa") { _ = model.deleteCard(id: card.id) }
    }
}
