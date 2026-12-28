package com.example.dala

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/**
 * Main-thread observable render state published by [DalaUiPipeline] through
 * [DalaBridge.setUiListener]. Updates are coalesced by the pipeline; Compose
 * recomposes once per drained snapshot.
 */
object DalaUiState {
    var root: DalaBinaryProtocol.Node? by mutableStateOf(null)
        private set
    var navVersion: Int by mutableStateOf(0)
        private set
    var transition: String by mutableStateOf("none")
        private set

    @JvmStatic
    fun publish(tree: DalaBinaryProtocol.Node?, transition: String) {
        root = tree
        this.transition = transition
        if (transition.isNotEmpty() && transition != "none") {
            navVersion += 1
        }
    }

    @JvmStatic
    fun attachBridgeListener() {
        DalaBridge.setUiListener { tree, transition ->
            publish(tree, transition)
        }
    }
}
