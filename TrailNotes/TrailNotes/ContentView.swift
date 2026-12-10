import SwiftUI

struct ContentView: View {
    private let trails = [
        Trail(name: "Pine Ridge"),
        Trail(name: "Cedar Loop"),
        Trail(name: "Silver Falls")
    ]

    var body: some View {
        NavigationStack {
            List(trails) { (trail: Trail) in
                Text(trail.name)
            }
            .navigationTitle("Trail Notes")
        }
    }
}

#Preview {
    ContentView()
}
