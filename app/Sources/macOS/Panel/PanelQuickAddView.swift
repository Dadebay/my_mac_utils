import SwiftUI
import SwiftData
import GlassDoKit

struct PanelQuickAddView: View {
    @Environment(\.modelContext) private var context
    @Environment(EdgePanelController.self) private var controller
    @Query private var tasks: [Task]
    @State private var newTaskTitle = ""
    @State private var saveError: String?
    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "plus")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Color.appAccent)
                .frame(width: 23, height: 23)
                .background(Circle().fill(Color.appAccent.opacity(0.14)))

            TextField(L10n.panelQuickAddPlaceholder, text: $newTaskTitle)
                .textFieldStyle(.plain)
                .font(.app(.bodyLarge, weight: .medium))
                .focused($isFocused)
                .onSubmit(addTask)

            if !newTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button(action: addTask) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 21, height: 21)
                        .background(Circle().fill(Color.appAccent))
                }
                .buttonStyle(.pressScale(reduceMotion ? 1 : 0.92))
                .help(L10n.s("Görev ekle", "Add task", "Добавить задачу"))
                .accessibilityLabel(L10n.s("Görev ekle", "Add task", "Добавить задачу"))
                .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 39)
        .background {
            RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                .fill(Color.primary.opacity(0.05))
                .overlay {
                    RoundedRectangle(cornerRadius: Layout.Radius.medium, style: .continuous)
                        .strokeBorder(
                            isFocused ? Color.appAccent.opacity(0.48) : Color.primary.opacity(0.09),
                            lineWidth: 0.75
                        )
                }
        }
        .animation(
            reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 1.0),
            value: newTaskTitle.isEmpty
        )
        .onChange(of: controller.quickAddRequested, initial: true) { _, requested in
            guard requested else { return }
            isFocused = true
            controller.quickAddRequested = false
        }
        .alert(L10n.s("Görev kaydedilemedi", "Could not save task", "Не удалось сохранить задачу"),
               isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
            Button("OK", role: .cancel) { saveError = nil }
        } message: {
            Text(saveError ?? "")
        }
    }

    private func addTask() {
        let trimmed = newTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let task = Task(title: trimmed)
        task.sortIndex = (tasks.map(\.sortIndex).max() ?? -1) + 1
        context.insert(task)
        do {
            try context.save()
            newTaskTitle = ""
            UsageStore.track(.quickAdd, source: .edgeRail)
        } catch {
            context.delete(task)
            saveError = error.localizedDescription
        }
    }
}
