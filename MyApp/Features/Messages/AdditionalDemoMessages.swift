import Foundation

@MainActor extension AppStore {
    func seedMoreDemoMessages() {
        let prefix = "oracle-demo-chat-\(me.id)-"
        guard !state.seed.messages.contains(where: { $0.id.hasPrefix(prefix) }) else { return }
        let people = Array((friends.isEmpty ? suggestions : friends).prefix(4))
        let conversations = [
            ["Are you free for a walk later?", "Yeah, after five works for me.", "Perfect. I'll meet you by the coffee place."],
            ["Still up for Saturday?", "Absolutely. Let's keep the afternoon free.", "Good. I'll send you a plan tomorrow."],
            ["That conversation stayed with me, by the way.", "Same here. We should do that more often.", "A proper catch-up next week?"],
            ["How's the thing you're building going?", "Starting to feel real. I've got a few new bits to show you.", "I want the tour when you're ready."]
        ]
        var candidate = state
        for (index, person) in people.enumerated() {
            for (line, text) in conversations[index].enumerated() {
                let incoming = line != 1
                candidate.seed.messages.append(ChatMessage(id: "\(prefix)\(person.id)-\(line)",
                    senderID: incoming ? person.id : me.id, recipientID: incoming ? me.id : person.id,
                    text: text, date: Date().addingTimeInterval(Double(-7200 - index * 3600 + line * 120))))
            }
        }
        if !people.isEmpty { _ = commitState(candidate) }
    }
}
