// DalaViewModel.swift — Shared state store between BEAM NIFs and SwiftUI.
// Decode/validation runs on the calling (BEAM dirty scheduler) thread; accepted
// frames are applied on the main thread through a lossless, coalescing pipeline.

import Combine
import SwiftUI

@objc(DalaViewModel) public class DalaViewModel: NSObject, ObservableObject {
    @objc public static let shared = DalaViewModel()

    @Published public var root: DalaNode? = nil
    @Published public var rootVersion: Int = 0
    @Published public var navVersion: Int = 0
    public var transition: String = "none"
    @Published public var startupPhase: String = "Starting…"
    @Published public var startupError: String? = nil

    // Protocol state is protected by stateLock. Retained protocol tree is
    // updated in generation order under the lock; the main thread only renders
    // the latest accepted snapshot (coalescing bursts without losing state).
    private let stateLock = NSLock()
    private var retainedProtocolTree: [AnyHashable: Any]? = nil
    private var appliedGeneration: UInt64 = 0
    private var pendingTree: [AnyHashable: Any]? = nil
    private var pendingTransition: String = "none"
    private var drainScheduled = false

    @objc public func setRoot(_ node: DalaNode?, transition: String) {
        DispatchQueue.main.async {
            self.applyRoot(node, transition: transition)
        }
    }

    private func applyRoot(_ node: DalaNode?, transition: String) {
        if let newRoot = node, let currentRoot = self.root, newRoot == currentRoot {
            if transition != "none" {
                self.transition = transition
                self.navVersion += 1
            }
            self.rootVersion += 1
            return
        }

        self.transition = transition
        self.root = node
        self.rootVersion += 1
        if transition != "none" {
            self.navVersion += 1
        }
    }

    @objc public func setRootFromJSON(_ json: String, transition: String) {
        guard let data = json.data(using: .utf8) else {
            NSLog("[Dala] Failed to convert JSON string to data")
            return
        }
        do {
            let obj = try JSONSerialization.jsonObject(with: data)
            guard let dict = obj as? [String: Any] else {
                NSLog("[Dala] JSON root is not a dictionary")
                return
            }
            let node = DalaNode.fromDictionary(dict)
            setRoot(node, transition: transition)
        } catch {
            NSLog("[Dala] JSON parse error: %@", error.localizedDescription)
        }
    }

    /// Decode/validate a v5 full-tree frame off-main and enqueue its application.
    /// Returns false synchronously if decoding fails or the generation is stale,
    /// allowing the renderer to fall back to a full-tree render.
    @objc public func setRootFromBinary(_ data: Data, transition: String) -> Bool {
        let decoded: [AnyHashable: Any]?
        do {
            decoded = try DalaBinaryProtocol.decodeFullTree(data)
        } catch {
            NSLog("[Dala] Failed to decode binary tree: %@", error.localizedDescription)
            return false
        }
        guard let tree = decoded else {
            NSLog("[Dala] Failed to decode binary tree")
            return false
        }
        let generation = (tree["generation"] as? NSNumber)?.uint64Value ?? 0

        stateLock.lock()
        if generation <= appliedGeneration && appliedGeneration != 0 {
            stateLock.unlock()
            NSLog("[Dala] Rejecting stale full tree generation %llu (current %llu)", generation, appliedGeneration)
            return false
        }
        retainedProtocolTree = tree
        appliedGeneration = generation
        pendingTree = tree
        pendingTransition = transition
        let schedule = !drainScheduled
        drainScheduled = true
        stateLock.unlock()

        if schedule {
            DispatchQueue.main.async { [weak self] in self?.drainPending() }
        }
        return true
    }

    /// Validate/apply a v5 patch frame against the retained protocol tree under
    /// the lock, then enqueue the latest snapshot for coalesced main-thread apply.
    @objc public func applyPatches(_ data: Data) -> Bool {
        stateLock.lock()
        guard let retained = retainedProtocolTree else {
            stateLock.unlock()
            NSLog("[Dala] Cannot apply patches: no retained protocol tree")
            return false
        }
        let tree: [AnyHashable: Any]
        do {
            tree = try DalaBinaryProtocol.applyPatches(data, toTree: retained)
        } catch {
            stateLock.unlock()
            NSLog("[Dala] Failed to apply binary patches: %@", error.localizedDescription)
            return false
        }
        let generation = (tree["generation"] as? NSNumber)?.uint64Value ?? 0
        if generation <= appliedGeneration {
            stateLock.unlock()
            NSLog("[Dala] Rejecting stale patch generation %llu (current %llu)", generation, appliedGeneration)
            return false
        }
        retainedProtocolTree = tree
        appliedGeneration = generation
        pendingTree = tree
        let schedule = !drainScheduled
        drainScheduled = true
        stateLock.unlock()

        if schedule {
            DispatchQueue.main.async { [weak self] in self?.drainPending() }
        }
        return true
    }

    private func drainPending() {
        stateLock.lock()
        guard let tree = pendingTree else {
            drainScheduled = false
            stateLock.unlock()
            return
        }
        pendingTree = nil
        let transition = pendingTransition
        pendingTransition = "none"
        drainScheduled = false
        stateLock.unlock()

        let node = DalaNode.decodeProtocolTreeDictionary(tree)
        applyRoot(node, transition: transition)

        stateLock.lock()
        let hasMore = pendingTree != nil
        if hasMore { drainScheduled = true }
        stateLock.unlock()

        if hasMore {
            DispatchQueue.main.async { [weak self] in self?.drainPending() }
        }
    }

    @objc public func setStartupPhase(_ phase: String) {
        DispatchQueue.main.async { self.startupPhase = phase }
    }

    @objc public func setStartupError(_ error: String?) {
        DispatchQueue.main.async { self.startupError = error }
    }
}

// UIHostingController subclass that intercepts the left-edge swipe gesture
// and forwards it to the BEAM as {:dala, :back}.
// Using UIScreenEdgePanGestureRecognizer rather than a SwiftUI DragGesture
// because it integrates cleanly with scroll views and doesn't require
// threading gesture priority through the view tree.
public class DalaHostingController: UIHostingController<DalaRootView> {
    override public func viewDidLoad() {
        super.viewDidLoad()
        let edgePan = UIScreenEdgePanGestureRecognizer(
            target: self, action: #selector(handleEdgePan(_:)))
        edgePan.edges = .left
        view.addGestureRecognizer(edgePan)
    }

    @objc private func handleEdgePan(_ gesture: UIScreenEdgePanGestureRecognizer) {
        if gesture.state == .ended {
            dala_handle_back()
        }
    }
}

// Factory: lets ObjC (AppDelegate.m) create the SwiftUI hosting controller
// without knowing about the generic UIHostingController<DalaRootView> type.
@objc(DalaUIFactory) public class DalaUIFactory: NSObject {
    @objc public static func makeRootViewController() -> UIViewController {
        return DalaHostingController(rootView: DalaRootView())
    }
}
