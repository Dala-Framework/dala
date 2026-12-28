package com.example.dala;

import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.List;

/** Host-JVM tests for the Android coalescing render pipeline and model mapping. */
public final class DalaUiPipelineHarness {
    private DalaUiPipelineHarness() {}

    private static void check(boolean condition, String message) {
        if (!condition) throw new AssertionError(message);
    }

    public static void main(String[] args) throws Exception {
        Path dir = Paths.get(args.length > 0 ? args[0] : "priv/protocol/vectors");
        byte[] fullTree = Files.readAllBytes(dir.resolve("full_tree_deep_wide_v5.bin"));
        byte[] patchFrame = Files.readAllBytes(dir.resolve("patch_ops_v5.bin"));
        byte[] baseTree = Files.readAllBytes(dir.resolve("patch_ops_base_v5.bin"));

        // Coalescing scheduler: queue tasks instead of running immediately.
        List<Runnable> scheduled = new ArrayList<>();
        List<DalaBinaryProtocol.Node> emitted = new ArrayList<>();
        List<String> transitions = new ArrayList<>();
        DalaUiPipeline pipeline = new DalaUiPipeline(scheduled::add, (tree, transition) -> {
            emitted.add(tree);
            transitions.add(transition);
        });

        check(pipeline.setRootFromBinary(fullTree, "push"), "full tree accepted");
        check(scheduled.size() == 1, "first drain scheduled");
        scheduled.remove(0).run();
        check(emitted.size() == 1 && transitions.get(0).equals("push"), "full tree emitted");
        check(DalaComposeModel.flatten(emitted.get(0)).size() == 8, "flatten maps all nodes");
        boolean sawTap = false;
        for (DalaBinaryProtocol.Node node : DalaComposeModel.flatten(emitted.get(0))) {
            DalaBinaryProtocol.EventBinding binding = DalaComposeModel.event(node, DalaProtocol.EVENT_TAP);
            if (binding != null && binding.regId == 42) sawTap = true;
        }
        check(sawTap, "event binding mapped to model");

        // Stale full tree rejected.
        check(!pipeline.setRootFromBinary(fullTree, "same"), "stale full tree rejected");

        // Patch base + patch frame with coalescing: two accepted frames before drain
        // still produce one final main-thread snapshot.
        DalaUiPipeline patchPipeline = new DalaUiPipeline(scheduled::add, (tree, transition) -> {
            emitted.add(tree);
        });
        emitted.clear();
        scheduled.clear();
        check(patchPipeline.setRootFromBinary(baseTree, "none"), "base accepted");
        scheduled.remove(0).run();
        int before = emitted.size();
        // Apply same patch twice: second must fail stale generation.
        check(patchPipeline.applyPatches(patchFrame), "patch applied");
        check(!patchPipeline.applyPatches(patchFrame), "stale patch rejected");
        check(scheduled.size() == 1, "patch drain scheduled once");
        scheduled.remove(0).run();
        check(emitted.size() == before + 1, "patch drain emitted once");
        check(patchPipeline.appliedGeneration() == 8, "generation updated");
        boolean sawUpdateEvents = false;
        for (DalaBinaryProtocol.Node node : DalaComposeModel.flatten(patchPipeline.retainedTree())) {
            for (DalaBinaryProtocol.EventBinding binding : node.events) {
                if (binding.kind == DalaProtocol.EVENT_TAP && binding.regId == 101) {
                    sawUpdateEvents = true;
                }
            }
        }
        check(sawUpdateEvents, "update_events applied");
        check(DalaComposeModel.stringProp(patchPipeline.retainedTree().children.get(0), DalaProtocol.FIELD_TEXT, "")
                .equals("Interned"), "text prop updated");

        // Malformed patch leaves retained state unchanged and reports failure.
        DalaBinaryProtocol.Node retainedBefore = patchPipeline.retainedTree();
        byte[] malformed = new byte[] { (byte) 0xDA, (byte) 0xA1, 5, 0, 0, 0, 2, 0, 9, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0x7F };
        check(!patchPipeline.applyPatches(malformed), "malformed patch rejected");
        check(patchPipeline.retainedTree() == retainedBefore, "failed patch leaves retained tree intact");

        System.out.println("android UI pipeline harness: all tests passed");
    }
}
