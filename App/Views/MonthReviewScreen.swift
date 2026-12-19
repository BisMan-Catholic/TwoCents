import SwiftUI
import CoreData
import Messages
import MessageUI

// MARK: - Month-End Review (Settings → Features)

/// Budget tab card on the 1st: last month's review is ready.
struct MonthReviewBanner: View {
    @ObservedObject var household: Household
    @State private var pending: Date?

    var body: some View {
        Group {
            if let pending {
                Section {
                    NavigationLink { MonthReviewView(household: household, month: pending) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Label("Your \(pending.formatted(.dateTime.month(.wide))) review is ready",
                                  systemImage: BudgetFeature.monthReview.systemImage)
                                .font(.headline)
                            Text("See what went over, what was left and where the leftover went.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                } footer: {
                    Button("Not Now") {
                        MonthReviewReminder.markSeen(household, month: pending)
                        self.pending = nil
                    }
                    .font(.footnote)
                    .buttonStyle(.borderless)
                }
            }
        }
        .onAppear {
            pending = MonthReviewReminder.pendingMonth(for: household)
            MonthReviewReminder.schedule(for: household)
        }
    }
}

/// One month's review, with a one-tap share into Messages.
struct MonthReviewView: View {
    @ObservedObject var household: Household
    let month: Date
    /// Watched so the review redraws when leftover money is moved into a goal.
    @FetchRequest private var contributions: FetchedResults<GoalContribution>
    @State private var composing = false

    init(household: Household, month: Date) {
        _household = ObservedObject(wrappedValue: household)
        self.month = BudgetStore.monthInterval(for: month).start
        _contributions = FetchRequest(sortDescriptors: [],
                                      predicate: NSPredicate(format: "household == %@", household))
    }

    private var isLastMonth: Bool {
        guard let last = Calendar.current.date(byAdding: .month, value: -1, to: .now) else { return false }
        return Calendar.current.isDate(month, equalTo: last, toGranularity: .month)
    }

    var body: some View {
        _ = contributions.count
        let review = BudgetStore.monthReview(for: household, month: month)
        return List {
            Section {
                MonthReviewCard(review: review).padding(.vertical, 4)
            }
            MonthReviewSections(review: review)
            if isLastMonth && household.isEnabled(.leftoverSweep) {
                LeftoverSweepBanner(household: household)
            }
            if !review.isEmpty {
                Section {
                    Button { composing = true } label: {
                        Label("Share in Messages", systemImage: "message.fill")
                    }
                    .disabled(!MFMessageComposeViewController.canSendText())
                    ShareLink(item: review.shareText()) {
                        Label("Share as Text", systemImage: "square.and.arrow.up")
                    }
                } footer: {
                    Text("Sends this review as a bubble. Tapping the bubble opens the review in the Two Cents iMessage app.")
                }
            }
        }
        .readableContentWidth()
        .navigationTitle("\(review.monthName()) Review")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $composing) {
            MessageComposer(message: MonthReviewBubble.message(for: review)) { composing = false }
                .ignoresSafeArea()
        }
        .onAppear { MonthReviewReminder.markSeen(household, month: month) }
    }
}

/// The system Messages compose sheet, with an iMessage app bubble ready to send.
private struct MessageComposer: UIViewControllerRepresentable {
    let message: MSMessage
    let onFinish: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let controller = MFMessageComposeViewController()
        controller.message = message
        controller.messageComposeDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: MFMessageComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let onFinish: () -> Void
        init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }

        func messageComposeViewController(_ controller: MFMessageComposeViewController,
                                          didFinishWith result: MessageComposeResult) {
            onFinish()
        }
    }
}
