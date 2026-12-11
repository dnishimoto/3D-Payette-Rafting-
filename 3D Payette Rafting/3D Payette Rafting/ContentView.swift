
//
//  ContentView.swift
//  3D Payette Rafting
//

import SwiftUI
import CoreData

struct ContentView: View {
    @Environment(\.managedObjectContext) private var viewContext

    @FetchRequest(
        sortDescriptors: [
            NSSortDescriptor(keyPath: \Item.timestamp, ascending: false)
        ],
        animation: .default
    )
    private var items: FetchedResults<Item>

    @State private var saveError: String?
    @State private var showingError = false

    var body: some View {
        NavigationStack {
            List {
                Section("Rafting Trips") {
                    if items.isEmpty {
                        ContentUnavailableView(
                            "No Rafting Trips",
                            systemImage: "water.waves",
                            description: Text(
                                "Your rafting experiences will appear here."
                            )
                        )
                    } else {
                        ForEach(items) { item in
                            NavigationLink {
                                tripDetail(item)
                            } label: {
                                HStack {
                                    Image(systemName: "water.waves")
                                        .foregroundStyle(.blue)

                                    VStack(alignment: .leading) {
                                        Text("Payette River Trip")
                                            .font(.headline)

                                        Text(
                                            item.timestamp.map {
                                                itemFormatter.string(from: $0)
                                            } ?? "Date unavailable"
                                        )
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                        .onDelete(perform: deleteItems)
                    }
                }
            }
            .navigationTitle("Payette Rafting")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: addItem) {
                        Label("New Trip", systemImage: "plus")
                    }
                }

                ToolbarItem(placement: .topBarLeading) {
                    EditButton()
                }
            }
            .alert("Unable to Save", isPresented: $showingError) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(saveError ?? "An unexpected error occurred.")
            }
        }
    }

    private func tripDetail(_ item: Item) -> some View {
        VStack(spacing: 20) {
            Image(systemName: "water.waves")
                .font(.system(size: 65))
                .foregroundStyle(.blue)

            Text("Payette River Adventure")
                .font(.title2)
                .bold()

            Text(
                item.timestamp.map {
                    itemFormatter.string(from: $0)
                } ?? "Date unavailable"
            )
            .foregroundStyle(.secondary)

            Spacer()
        }
        .padding()
        .navigationTitle("Trip Details")
    }

    private func addItem() {
        let newItem = Item(context: viewContext)
        newItem.timestamp = Date()

        saveContext()
    }

    private func deleteItems(offsets: IndexSet) {
        for index in offsets {
            viewContext.delete(items[index])
        }

        saveContext()
    }

    private func saveContext() {
        do {
            try viewContext.save()
        } catch {
            viewContext.rollback()

            saveError = error.localizedDescription
            showingError = true
        }
    }
}

private let itemFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateStyle = .medium
    formatter.timeStyle = .short
    return formatter
}()

#Preview {
    ContentView()
        .environment(
            \.managedObjectContext,
            PersistenceController.preview.container.viewContext
        )
}
