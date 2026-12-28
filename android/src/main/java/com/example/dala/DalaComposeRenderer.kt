package com.example.dala

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import org.json.JSONObject

/** Compose renderer for the retained protocol v5 tree. */
@Composable
fun DalaComposeRoot(
    root: DalaBinaryProtocol.Node?,
    navVersion: Int = 0,
    modifier: Modifier = Modifier
) {
    key(navVersion) {
        Box(modifier = modifier.fillMaxSize()) {
            if (root == null) {
                Text("Loading…", modifier = Modifier.padding(16.dp))
            } else {
                DalaComposeNode(root)
            }
        }
    }
}

@Composable
fun DalaHost(modifier: Modifier = Modifier) {
    DalaComposeRoot(DalaUiState.root, DalaUiState.navVersion, modifier)
}

/** Call from the host Activity before rendering Compose content. */
fun attachDalaComposeRenderer() {
    DalaUiState.attachBridgeListener()
}

private fun stringProp(node: DalaBinaryProtocol.Node, tag: Int, fallback: String = ""): String =
    DalaComposeModel.stringProp(node, tag, fallback)

private fun boolProp(node: DalaBinaryProtocol.Node, tag: Int, fallback: Boolean = false): Boolean =
    DalaComposeModel.boolProp(node, tag, fallback)

private fun doubleProp(node: DalaBinaryProtocol.Node, tag: Int, fallback: Double): Double =
    DalaComposeModel.numberProp(node, tag, fallback)

private fun intProp(node: DalaBinaryProtocol.Node, tag: Int, fallback: Int): Int =
    DalaComposeModel.intProp(node, tag, fallback)

private fun binding(node: DalaBinaryProtocol.Node, kind: Int): DalaBinaryProtocol.EventBinding? =
    DalaComposeModel.event(node, kind)

private fun tapHandler(node: DalaBinaryProtocol.Node, kind: Int = DalaProtocol.EVENT_TAP): (() -> Unit)? {
    val binding = binding(node, kind) ?: return null
    return { DalaBridge.uiEventVoid(binding.regId, kind) }
}

private fun stringHandler(node: DalaBinaryProtocol.Node, kind: Int): ((String) -> Unit)? {
    val binding = binding(node, kind) ?: return null
    return { value -> DalaBridge.uiEventString(binding.regId, kind, value) }
}

private fun boolHandler(node: DalaBinaryProtocol.Node, kind: Int): ((Boolean) -> Unit)? {
    val binding = binding(node, kind) ?: return null
    return { value -> DalaBridge.uiEventBool(binding.regId, kind, value) }
}

private fun doubleHandler(node: DalaBinaryProtocol.Node, kind: Int): ((Double) -> Unit)? {
    val binding = binding(node, kind) ?: return null
    return { value -> DalaBridge.uiEventDouble(binding.regId, kind, value) }
}

private fun jsonHandler(node: DalaBinaryProtocol.Node, kind: Int, payload: () -> JSONObject): (() -> Unit)? {
    val binding = binding(node, kind) ?: return null
    return { DalaBridge.uiEventJson(binding.regId, kind, payload().toString()) }
}

private fun colorProp(node: DalaBinaryProtocol.Node, tag: Int): Color? {
    val raw = stringProp(node, tag, "")
    if (raw.isEmpty()) return null
    return try {
        Color(android.graphics.Color.parseColor(raw))
    } catch (_: Exception) {
        null
    }
}

private fun dalaNodeModifier(node: DalaBinaryProtocol.Node, base: Modifier): Modifier {
    var modifier = base
    val padding = doubleProp(node, DalaProtocol.FIELD_PADDING, 0.0)
    if (padding > 0) modifier = modifier.padding(padding.dp)
    val width = doubleProp(node, DalaProtocol.FIELD_WIDTH, 0.0)
    if (width > 0) modifier = modifier.width(width.dp)
    val height = doubleProp(node, DalaProtocol.FIELD_HEIGHT, 0.0)
    if (height > 0) modifier = modifier.height(height.dp)
    colorProp(node, DalaProtocol.FIELD_BACKGROUND)?.let { modifier = modifier.background(it) }
    colorProp(node, DalaProtocol.FIELD_COLOR)?.let { modifier = modifier.border(0.dp, it) }
    return modifier
}

@Composable
fun DalaComposeNode(node: DalaBinaryProtocol.Node, modifier: Modifier = Modifier) {
    val base = dalaNodeModifier(node, modifier)
    val tap = tapHandler(node)
    val clickableModifier = if (tap != null) base.clickable { tap() } else base
    val text = stringProp(node, DalaProtocol.FIELD_TEXT)
        .ifEmpty { stringProp(node, DalaProtocol.FIELD_TITLE) }
        .ifEmpty { stringProp(node, DalaProtocol.FIELD_LABEL) }

    when (node.kind) {
        DalaProtocol.KIND_COLUMN, DalaProtocol.KIND_ROW, DalaProtocol.KIND_BOX,
        DalaProtocol.KIND_SAFE_AREA, DalaProtocol.KIND_CARD, DalaProtocol.KIND_PRESSABLE,
        DalaProtocol.KIND_MODAL, DalaProtocol.KIND_BOTTOM_SHEET,
        DalaProtocol.KIND_REFRESH_CONTROL, DalaProtocol.KIND_STATUS_BAR,
        DalaProtocol.KIND_NAV_BAR, DalaProtocol.KIND_APP_BAR -> {
            val containerModifier = if (node.kind == DalaProtocol.KIND_ROW || node.kind == DalaProtocol.KIND_NAV_BAR || node.kind == DalaProtocol.KIND_APP_BAR)
                clickableModifier.horizontalScroll(rememberScrollState())
            else clickableModifier
            if (node.kind == DalaProtocol.KIND_ROW) {
                Row(containerModifier, verticalAlignment = Alignment.CenterVertically) {
                    node.children.forEach { DalaComposeNode(it) }
                }
            } else {
                Column(containerModifier.verticalScroll(rememberScrollState())) {
                    if (text.isNotEmpty()) Text(text)
                    node.children.forEach { DalaComposeNode(it) }
                }
            }
        }
        DalaProtocol.KIND_SCROLL, DalaProtocol.KIND_PAGER, DalaProtocol.KIND_CAROUSEL,
        DalaProtocol.KIND_LIST, DalaProtocol.KIND_LIST_ITEM, DalaProtocol.KIND_GRID,
        DalaProtocol.KIND_NAV_DRAWER, DalaProtocol.KIND_NAV_RAIL, DalaProtocol.KIND_MENU,
        DalaProtocol.KIND_SWIPE_ACTIONS, DalaProtocol.KIND_TAB_BAR, DalaProtocol.KIND_SEGMENTED_BUTTON,
        DalaProtocol.KIND_STEPPER -> {
            Column(clickableModifier.verticalScroll(rememberScrollState())) {
                node.children.forEach { DalaComposeNode(it) }
                if (node.kind == DalaProtocol.KIND_TAB_BAR || node.kind == DalaProtocol.KIND_SEGMENTED_BUTTON) {
                    tap?.let { Text("Select", Modifier.clickable { it() }) }
                }
            }
        }
        DalaProtocol.KIND_TEXT, DalaProtocol.KIND_RICH_TEXT, DalaProtocol.KIND_LINK,
        DalaProtocol.KIND_BADGE, DalaProtocol.KIND_CHIP, DalaProtocol.KIND_SKELETON,
        DalaProtocol.KIND_EMPTY_STATE -> {
            Text(
                text = text,
                modifier = clickableModifier,
                fontSize = doubleProp(node, DalaProtocol.FIELD_FIXED_SIZE, 0.0).takeIf { it > 0 }?.sp ?: 14.sp,
                fontWeight = if (node.kind == DalaProtocol.KIND_TEXT) FontWeight.Normal else FontWeight.Medium,
                fontStyle = if (boolProp(node, DalaProtocol.FIELD_UNDERLINE, false)) FontStyle.Italic else FontStyle.Normal
            )
        }
        DalaProtocol.KIND_BUTTON, DalaProtocol.KIND_ICON_BUTTON, DalaProtocol.KIND_FAB,
        DalaProtocol.KIND_DIVIDER, DalaProtocol.KIND_SPACER, DalaProtocol.KIND_ACTIVITY_INDICATOR,
        DalaProtocol.KIND_PROGRESS_BAR, DalaProtocol.KIND_ICON, DalaProtocol.KIND_AVATAR,
        DalaProtocol.KIND_IMAGE, DalaProtocol.KIND_VIDEO, DalaProtocol.KIND_CAMERA_PREVIEW,
        DalaProtocol.KIND_WEBVIEW, DalaProtocol.KIND_NATIVE_VIEW -> {
            when (node.kind) {
                DalaProtocol.KIND_BUTTON, DalaProtocol.KIND_ICON_BUTTON, DalaProtocol.KIND_FAB -> {
                    Button(onClick = tap ?: {}, enabled = !boolProp(node, DalaProtocol.FIELD_DISABLED, false), modifier = clickableModifier) {
                        Text(text.ifEmpty { "Button" })
                    }
                }
                DalaProtocol.KIND_DIVIDER -> Divider(modifier = clickableModifier)
                DalaProtocol.KIND_SPACER -> Spacer(modifier = clickableModifier.height(doubleProp(node, DalaProtocol.FIELD_FIXED_SIZE, 8.0).dp))
                DalaProtocol.KIND_ACTIVITY_INDICATOR -> CircularProgressIndicator(modifier = clickableModifier)
                DalaProtocol.KIND_PROGRESS_BAR -> LinearProgressIndicator(progress = doubleProp(node, DalaProtocol.FIELD_VALUE, 0.0).toFloat().coerceIn(0f, 1f), modifier = clickableModifier)
                DalaProtocol.KIND_ICON -> Text(text.ifEmpty { "★" }, modifier = clickableModifier)
                DalaProtocol.KIND_AVATAR -> Box(clickableModifier.size(40.dp).background(Color.Gray, RoundedCornerShape(20.dp)), contentAlignment = Alignment.Center) { Text(text.take(1)) }
                DalaProtocol.KIND_IMAGE, DalaProtocol.KIND_VIDEO, DalaProtocol.KIND_CAMERA_PREVIEW, DalaProtocol.KIND_WEBVIEW -> {
                    Box(clickableModifier.size(120.dp).border(1.dp, Color.Gray), contentAlignment = Alignment.Center) {
                        Text(text.ifEmpty { DalaProtocol.kindName(node.kind) ?: "media" })
                    }
                }
                DalaProtocol.KIND_NATIVE_VIEW -> {
                    val handle = node.props[DalaProtocol.FIELD_VALUE]?.toString()?.toLongOrNull() ?: 0L
                    val send = tapHandler(node)
                    Box(clickableModifier.size(80.dp).border(1.dp, Color.Gray), contentAlignment = Alignment.Center) {
                        Text(text.ifEmpty { "Native" }, Modifier.clickable {
                            if (handle > 0) DalaBridge.uiComponentEvent(handle, "tap", "{}") else send?.invoke()
                        })
                    }
                }
            }
        }
        DalaProtocol.KIND_TEXT_FIELD, DalaProtocol.KIND_SEARCH_BAR -> {
            var value by remember(node.id, text) { mutableStateOf(text) }
            val change = stringHandler(node, DalaProtocol.EVENT_CHANGE)
            val submit = tapHandler(node, DalaProtocol.EVENT_SUBMIT)
            val focus = tapHandler(node, DalaProtocol.EVENT_FOCUS)
            val blur = tapHandler(node, DalaProtocol.EVENT_BLUR)
            var wasFocused by remember { mutableStateOf(false) }
            TextField(
                value = value,
                onValueChange = { value = it; change?.invoke(it) },
                placeholder = { Text(stringProp(node, DalaProtocol.FIELD_PLACEHOLDER)) },
                enabled = !boolProp(node, DalaProtocol.FIELD_DISABLED, false),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Text),
                keyboardActions = KeyboardActions(onDone = { submit?.invoke() }),
                modifier = base.onFocusChanged {
                    if (it.isFocused && !wasFocused) focus?.invoke()
                    if (!it.isFocused && wasFocused) blur?.invoke()
                    wasFocused = it.isFocused
                }
            )
        }
        DalaProtocol.KIND_TOGGLE, DalaProtocol.KIND_SWITCH, DalaProtocol.KIND_CHECKBOX,
        DalaProtocol.KIND_RADIO -> {
            var checked by remember(node.id, boolProp(node, DalaProtocol.FIELD_VALUE, false)) {
                mutableStateOf(boolProp(node, DalaProtocol.FIELD_VALUE, false))
            }
            val change = boolHandler(node, DalaProtocol.EVENT_CHANGE)
            when (node.kind) {
                DalaProtocol.KIND_CHECKBOX -> Checkbox(checked = checked, onCheckedChange = { checked = it; change?.invoke(it) }, modifier = base)
                DalaProtocol.KIND_RADIO -> RadioButton(selected = checked, onClick = { checked = !checked; change?.invoke(checked) }, modifier = base)
                else -> Switch(checked = checked, onCheckedChange = { checked = it; change?.invoke(it) }, modifier = base)
            }
        }
        DalaProtocol.KIND_SLIDER, DalaProtocol.KIND_DATE_PICKER, DalaProtocol.KIND_TIME_PICKER -> {
            var value by remember(node.id, doubleProp(node, DalaProtocol.FIELD_VALUE, 0.0)) {
                mutableStateOf(doubleProp(node, DalaProtocol.FIELD_VALUE, 0.0).toFloat())
            }
            val change = doubleHandler(node, DalaProtocol.EVENT_CHANGE)
            Slider(value = value, onValueChange = { value = it; change?.invoke(it.toDouble()) }, modifier = base)
        }
        DalaProtocol.KIND_DROPDOWN_SELECT -> {
            val options = stringProp(node, DalaProtocol.FIELD_OPTIONS, "")
            val change = stringHandler(node, DalaProtocol.EVENT_CHANGE) ?: stringHandler(node, DalaProtocol.EVENT_SELECT)
            var expanded by remember { mutableStateOf(false) }
            Box(base) {
                OutlinedButton(onClick = { expanded = true }) {
                    Text(stringProp(node, DalaProtocol.FIELD_VALUE).ifEmpty { stringProp(node, DalaProtocol.FIELD_LABEL, "Select") })
                }
                DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
                    DropdownMenuItem(
                        text = { Text(options.ifEmpty { "Option" }) },
                        onClick = {
                            expanded = false
                            change?.invoke(options)
                        }
                    )
                }
            }
        }
        DalaProtocol.KIND_SNACKBAR -> {
            Snackbar(modifier = clickableModifier) { Text(text) }
        }
        DalaProtocol.KIND_TOOLTIP -> {
            Text(text, modifier = clickableModifier)
        }
        else -> {
            Text(text.ifEmpty { "[${DalaProtocol.kindName(node.kind) ?: node.kind}]" }, modifier = clickableModifier)
        }
    }
}
