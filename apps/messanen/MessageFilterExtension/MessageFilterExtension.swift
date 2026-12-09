// Sandboxed IdentityLookup Message Filter Extension for Messanen.
// INVARIANT: 100% offline, read-only App Group access, zero network calls, zero Core ML allocations,
// <2 ms pure-Swift inference so battery impact is effectively zero and Jetsam OOM is impossible.

import Foundation
import IdentityLookup
import MessanenCore

final class MessageFilterExtension: ILMessageFilterExtension {}

extension MessageFilterExtension: ILMessageFilterQueryHandling, ILMessageFilterCapabilitiesQueryHandling {
    private static var appGroupID: String {
        (Bundle.main.object(forInfoDictionaryKey: "MessanenAppGroup") as? String)
            ?? "group.studio.bulkhead.dev.messanen"
    }

    func handle(
        _ capabilitiesQueryRequest: ILMessageFilterCapabilitiesQueryRequest,
        context: ILMessageFilterExtensionContext,
        completion: @escaping (ILMessageFilterCapabilitiesQueryResponse) -> Void
    ) {
        let response = ILMessageFilterCapabilitiesQueryResponse()
        response.transactionalSubActions = [
            .transactionalOthers,
            .transactionalFinance,
            .transactionalOrders,
            .transactionalReminders,
            .transactionalHealth,
            .transactionalCarrier,
        ]
        response.promotionalSubActions = [
            .promotionalOthers,
            .promotionalOffers,
            .promotionalCoupons,
        ]
        completion(response)
    }

    func handle(
        _ queryRequest: ILMessageFilterQueryRequest,
        context: ILMessageFilterExtensionContext,
        completion: @escaping (ILMessageFilterQueryResponse) -> Void
    ) {
        let pack = SharedPackStore.loadReadOnly(appGroupID: Self.appGroupID)
        let pendingBlocked = SharedReportQueue.shared.pendingBlockedSenders()
        let evaluator = FilterEvaluator(pack: pack, pendingBlockedSenders: pendingBlocked)

        let message = SMSMessage(
            sender: queryRequest.sender ?? "",
            body: queryRequest.messageBody ?? "",
            receiverISOCountryCode: queryRequest.receiverISOCountryCode
        )
        let decision = evaluator.evaluate(message)

        let response = ILMessageFilterQueryResponse()
        response.action = Self.mapAction(decision.action)
        response.subAction = Self.mapSubAction(decision.subAction)
        completion(response)
    }

    private static func mapAction(_ action: FilterAction) -> ILMessageFilterAction {
        switch action {
        case .allow: return .allow
        case .junk: return .junk
        case .promotion: return .promotion
        case .transaction: return .transaction
        case .none: return .none
        }
    }

    private static func mapSubAction(_ sub: FilterSubAction) -> ILMessageFilterSubAction {
        switch sub {
        case .none: return .none
        case .transactionalOthers: return .transactionalOthers
        case .transactionalFinance: return .transactionalFinance
        case .transactionalOrders: return .transactionalOrders
        case .transactionalReminders: return .transactionalReminders
        case .transactionalHealth: return .transactionalHealth
        case .transactionalCarrier: return .transactionalCarrier
        case .promotionalOthers: return .promotionalOthers
        case .promotionalOffers: return .promotionalOffers
        case .promotionalCoupons: return .promotionalCoupons
        }
    }
}
