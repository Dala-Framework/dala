package com.example.dala;

/**
 * Pure-Java render state pipeline for Android: retains the latest v5 tree,
 * applies full-tree and patch frames in generation order, and coalesces bursts
 * of updates into one main-thread render of the latest state.
 */
public final class DalaUiPipeline {
    public interface Listener {
        void onTreeUpdated(DalaBinaryProtocol.Node tree, String transition);
    }

    public interface Scheduler {
        void schedule(Runnable task);
    }

    private final Object lock = new Object();
    private final Scheduler scheduler;
    private final Listener listener;

    private DalaBinaryProtocol.Node retainedTree;
    private DalaBinaryProtocol.Node pendingTree;
    private long appliedGeneration;
    private String pendingTransition = "none";
    private boolean drainScheduled;

    public DalaUiPipeline(Scheduler scheduler, Listener listener) {
        this.scheduler = scheduler;
        this.listener = listener;
    }

    /** Accept a v5 full-tree frame. Returns false on decode error or stale generation. */
    public boolean setRootFromBinary(byte[] data, String transition) {
        DalaBinaryProtocol.Node tree;
        try {
            tree = DalaBinaryProtocol.decodeFullTree(data);
        } catch (DalaBinaryProtocol.ProtocolException e) {
            return false;
        }

        synchronized (lock) {
            if (retainedTree != null && tree.generation <= appliedGeneration) {
                return false;
            }
            retainedTree = tree;
            appliedGeneration = tree.generation;
            pendingTree = tree;
            pendingTransition = transition == null ? "none" : transition;
            scheduleDrainLocked();
            return true;
        }
    }

    /** Validate/apply a v5 patch frame to the retained tree. Returns false on failure/staleness. */
    public boolean applyPatches(byte[] data) {
        synchronized (lock) {
            if (retainedTree == null) return false;

            DalaBinaryProtocol.Node updated;
            try {
                updated = DalaBinaryProtocol.applyPatches(retainedTree, data);
            } catch (DalaBinaryProtocol.ProtocolException e) {
                return false;
            }
            if (updated.generation <= appliedGeneration) {
                return false;
            }
            retainedTree = updated;
            appliedGeneration = updated.generation;
            pendingTree = updated;
            scheduleDrainLocked();
            return true;
        }
    }

    private void scheduleDrainLocked() {
        if (!drainScheduled) {
            drainScheduled = true;
            scheduler.schedule(this::drainPending);
        }
    }

    private void drainPending() {
        DalaBinaryProtocol.Node tree;
        String transition;

        synchronized (lock) {
            if (pendingTree == null) {
                drainScheduled = false;
                return;
            }
            tree = pendingTree;
            transition = pendingTransition;
            pendingTree = null;
            pendingTransition = "none";
            drainScheduled = false;
        }

        if (listener != null) {
            listener.onTreeUpdated(tree, transition);
        }

        boolean hasMore;
        synchronized (lock) {
            hasMore = pendingTree != null;
            if (hasMore) drainScheduled = true;
        }
        if (hasMore) {
            scheduler.schedule(this::drainPending);
        }
    }

    public DalaBinaryProtocol.Node retainedTree() {
        synchronized (lock) {
            return retainedTree;
        }
    }

    public long appliedGeneration() {
        synchronized (lock) {
            return appliedGeneration;
        }
    }

    public void reset() {
        synchronized (lock) {
            retainedTree = null;
            pendingTree = null;
            appliedGeneration = 0;
            pendingTransition = "none";
            drainScheduled = false;
        }
    }
}
