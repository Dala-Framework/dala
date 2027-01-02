package com.example.dala

import android.app.DatePickerDialog
import android.app.TimePickerDialog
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
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.util.Calendar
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

private fun binding(node: DalaBinaryProtocol.Node, kind: Int): DalaBinaryProtocol.EventBinding? =
    DalaComposeModel.event(node, kind)

private fun emitVoid(node: DalaBinaryProtocol.Node, kind: Int = DalaProtocol.EVENT_TAP): (() -> Unit)? {
    if (DalaComposeModel.disabled(node)) return null
    val b = binding(node, kind) ?: return null
    return { DalaBridge.uiEventVoid(b.regId, kind) }
}

private fun emitString(node: DalaBinaryProtocol.Node, kind: Int): ((String) -> Unit)? {
    if (DalaComposeModel.disabled(node)) return null
    val b = binding(node, kind) ?: return null
    return { value -> DalaBridge.uiEventString(b.regId, kind, value) }
}

private fun emitBool(node: DalaBinaryProtocol.Node, kind: Int): ((Boolean) -> Unit)? {
    if (DalaComposeModel.disabled(node)) return null
    val b = binding(node, kind) ?: return null
    return { value -> DalaBridge.uiEventBool(b.regId, kind, value) }
}

private fun emitDouble(node: DalaBinaryProtocol.Node, kind: Int): ((Double) -> Unit)? {
    if (DalaComposeModel.disabled(node)) return null
    val b = binding(node, kind) ?: return null
    return { value -> DalaBridge.uiEventDouble(b.regId, kind, value) }
}

private fun emitJson(node: DalaBinaryProtocol.Node, kind: Int, payload: () -> JSONObject): (() -> Unit)? {
    if (DalaComposeModel.disabled(node)) return null
    val b = binding(node, kind) ?: return null
    return { DalaBridge.uiEventJson(b.regId, kind, payload().toString()) }
}

private fun color(node: DalaBinaryProtocol.Node, tag: Int): Color? {
    val intColor = DalaComposeModel.color(node, tag) ?: return null
    return Color(intColor)
}

private fun textAlign(align: String): TextAlign = when (align.lowercase()) {
    "center" -> TextAlign.Center
    "right", "end" -> TextAlign.End
    "justify" -> TextAlign.Justify
    else -> TextAlign.Start
}

private fun horizontalAlignment(align: String): Alignment.Horizontal = when (align.lowercase()) {
    "center" -> Alignment.CenterHorizontally
    "right", "end" -> Alignment.End
    else -> Alignment.Start
}

private fun verticalAlignment(align: String): Alignment.Vertical = when (align.lowercase()) {
    "center" -> Alignment.CenterVertically
    "bottom", "end" -> Alignment.Bottom
    else -> Alignment.Top
}

private fun dalaNodeModifier(node: DalaBinaryProtocol.Node, base: Modifier): Modifier {
    var modifier = base
    val padding = DalaComposeModel.paddingPx(node)
    if (padding > 0) modifier = modifier.padding(padding.dp)
    val width = DalaComposeModel.widthPx(node)
    if (width > 0) modifier = modifier.width(width.dp)
    val height = DalaComposeModel.heightPx(node)
    if (height > 0) modifier = modifier.height(height.dp)
    val bg = color(node, DalaProtocol.FIELD_BACKGROUND)
    val radius = DalaComposeModel.cornerRadiusPx(node)
    if (bg != null) {
        modifier = modifier.background(bg, RoundedCornerShape(radius.dp))
    }
    val borderColor = color(node, DalaProtocol.FIELD_COLOR)
    val borderWidth = DalaComposeModel.borderWidthPx(node)
    if (borderColor != null && borderWidth > 0f) {
        modifier = modifier.border(borderWidth.dp, borderColor, RoundedCornerShape(radius.dp))
    }
    return modifier
}

@Composable
private fun UnsupportedFallback(node: DalaBinaryProtocol.Node, spec: DalaComposeModel.RenderSpec, modifier: Modifier = Modifier) {
    val label = DalaComposeModel.text(node).ifEmpty { spec.kindName }
    val reason = spec.fallbackReason ?: "Unsupported component."
    Column(
        modifier = modifier.border(1.dp, Color(0xFFCC8800), RoundedCornerShape(6.dp))
            .padding(8.dp)
    ) {
        Text(label, fontWeight = FontWeight.SemiBold)
        Text(reason, fontSize = 12.sp, color = Color(0xFF885500))
        node.children.forEach { DalaComposeNode(it) }
    }
}

@Composable
private fun DalaChildren(nodes: List<DalaBinaryProtocol.Node>) {
    nodes.forEach { child -> DalaComposeNode(child) }
}

@Composable
private fun DalaTextNode(node: DalaBinaryProtocol.Node, modifier: Modifier, defaultWeight: FontWeight = FontWeight.Normal) {
    val text = DalaComposeModel.text(node)
    val c = color(node, DalaProtocol.FIELD_COLOR) ?: Color.Unspecified
    val size = DalaComposeModel.fontSizeSp(node, 14f)
    val align = textAlign(DalaComposeModel.textAlign(node))
    val weight = when (DalaComposeModel.fontWeight(node).lowercase()) {
        "bold", "700" -> FontWeight.Bold
        "semibold", "600" -> FontWeight.SemiBold
        "medium", "500" -> FontWeight.Medium
        else -> defaultWeight
    }
    val decoration = if (DalaComposeModel.underline(node)) TextDecoration.Underline else TextDecoration.None
    Text(
        text = text,
        modifier = modifier,
        color = c,
        fontSize = size.sp,
        textAlign = align,
        fontWeight = weight,
        textDecoration = decoration,
        fontStyle = FontStyle.Normal
    )
}

@Composable
fun DalaComposeNode(node: DalaBinaryProtocol.Node, modifier: Modifier = Modifier) {
    val spec = DalaComposeModel.renderSpec(node)
    val base = dalaNodeModifier(node, modifier)
    val disabled = DalaComposeModel.disabled(node)
    val tap = emitVoid(node, DalaProtocol.EVENT_TAP)
    val clickable = if (tap != null) base.clickable(enabled = !disabled) { tap() } else base

    if (!spec.isSupported) {
        UnsupportedFallback(node, spec, clickable)
        return
    }

    when (node.kind) {
        DalaProtocol.KIND_COLUMN, DalaProtocol.KIND_BOX, DalaProtocol.KIND_SAFE_AREA,
        DalaProtocol.KIND_PRESSABLE, DalaProtocol.KIND_REFRESH_CONTROL, DalaProtocol.KIND_STATUS_BAR -> {
            Column(clickable, horizontalAlignment = horizontalAlignment(DalaComposeModel.textAlign(node))) {
                DalaChildren(node.children)
            }
        }
        DalaProtocol.KIND_ROW -> {
            Row(clickable, verticalAlignment = verticalAlignment("center")) {
                DalaChildren(node.children)
            }
        }
        DalaProtocol.KIND_SCROLL -> {
            val axis = DalaComposeModel.stringProp(node, DalaProtocol.FIELD_FLEX_DIRECTION, "column")
            if (axis == "row" || axis == "horizontal") {
                Row(clickable.horizontalScroll(rememberScrollState())) { DalaChildren(node.children) }
            } else {
                Column(clickable.verticalScroll(rememberScrollState())) { DalaChildren(node.children) }
            }
        }
        DalaProtocol.KIND_GRID -> {
            // Simple grid: vertical column of rows chunked by 2.
            val cols = 2
            Column(clickable) {
                node.children.chunked(cols).forEach { rowItems ->
                    Row(Modifier.fillMaxWidth()) {
                        rowItems.forEach { child ->
                            Box(Modifier.weight(1f)) { DalaComposeNode(child) }
                        }
                    }
                }
            }
        }
        DalaProtocol.KIND_CARD -> {
            Card(modifier = clickable, shape = RoundedCornerShape(DalaComposeModel.cornerRadiusPx(node).dp)) {
                Column(Modifier.padding(DalaComposeModel.paddingPx(node).coerceAtLeast(8).dp)) {
                    val title = DalaComposeModel.text(node)
                    if (title.isNotEmpty()) Text(title, fontWeight = FontWeight.SemiBold)
                    DalaChildren(node.children)
                }
            }
        }
        DalaProtocol.KIND_BADGE -> {
            Box(clickable.background(Color(0xFFE0E0E0), RoundedCornerShape(12.dp)).padding(horizontal = 8.dp, vertical = 4.dp)) {
                DalaTextNode(node, Modifier, FontWeight.Medium)
            }
        }
        DalaProtocol.KIND_TOOLTIP -> {
            Box(clickable.background(Color(0xFF333333), RoundedCornerShape(6.dp)).padding(horizontal = 8.dp, vertical = 4.dp)) {
                val text = DalaComposeModel.text(node)
                Text(text, color = Color.White, fontSize = 12.sp)
            }
        }
        DalaProtocol.KIND_MODAL, DalaProtocol.KIND_BOTTOM_SHEET -> {
            val dismiss = emitVoid(node, DalaProtocol.EVENT_DISMISS)
                ?: emitVoid(node, DalaProtocol.EVENT_TAP)
            AlertDialog(
                onDismissRequest = { dismiss?.invoke() },
                confirmButton = {
                    TextButton(onClick = { dismiss?.invoke() }, enabled = !disabled) { Text("Close") }
                },
                title = { Text(DalaComposeModel.text(node).ifEmpty { spec.kindName }) },
                text = { Column { DalaChildren(node.children) } }
            )
        }

        DalaProtocol.KIND_TEXT, DalaProtocol.KIND_RICH_TEXT, DalaProtocol.KIND_LINK,
        DalaProtocol.KIND_SKELETON, DalaProtocol.KIND_EMPTY_STATE -> {
            DalaTextNode(node, clickable)
        }
        DalaProtocol.KIND_CHIP -> {
            AssistChip(onClick = { if (!disabled) tap?.invoke() }, enabled = !disabled, label = { Text(DalaComposeModel.text(node)) }, modifier = base)
        }

        DalaProtocol.KIND_BUTTON, DalaProtocol.KIND_ICON_BUTTON, DalaProtocol.KIND_FAB -> {
            Button(onClick = { tap?.invoke() }, enabled = !disabled, modifier = base) {
                Text(DalaComposeModel.text(node).ifEmpty { if (node.kind == DalaProtocol.KIND_FAB) "+" else "Button" })
            }
        }
        DalaProtocol.KIND_ICON -> {
            val name = DalaComposeModel.stringProp(node, DalaProtocol.FIELD_LABEL, DalaComposeModel.text(node))
            Text(name.ifEmpty { "•" }, modifier = clickable, color = color(node, DalaProtocol.FIELD_COLOR) ?: Color.Unspecified)
        }
        DalaProtocol.KIND_AVATAR -> {
            val label = DalaComposeModel.text(node)
            Box(clickable.size(40.dp).background(Color(0xFFBDBDBD), RoundedCornerShape(20.dp)), contentAlignment = Alignment.Center) {
                Text(label.take(1).ifEmpty { "?" })
            }
        }
        DalaProtocol.KIND_DIVIDER -> Divider(modifier = clickable)
        DalaProtocol.KIND_SPACER -> Spacer(modifier = clickable.height(DalaComposeModel.fontSizeSp(node, 8f).dp).width(DalaComposeModel.widthPx(node).dp))
        DalaProtocol.KIND_ACTIVITY_INDICATOR -> CircularProgressIndicator(modifier = clickable)
        DalaProtocol.KIND_PROGRESS_BAR -> {
            val v = DalaComposeModel.numericValue(node, 0.0).toFloat().coerceIn(0f, 1f)
            LinearProgressIndicator(progress = v, modifier = clickable.fillMaxWidth())
        }

        DalaProtocol.KIND_IMAGE -> {
            val src = DalaComposeModel.stringProp(node, DalaProtocol.FIELD_URL, DalaComposeModel.text(node))
            Box(clickable.fillMaxWidth().height(160.dp).border(1.dp, Color.Gray, RoundedCornerShape(4.dp)), contentAlignment = Alignment.Center) {
                Text(src.ifEmpty { "Image" })
            }
        }
        DalaProtocol.KIND_VIDEO, DalaProtocol.KIND_WEBVIEW -> {
            val src = DalaComposeModel.stringProp(node, DalaProtocol.FIELD_URL, DalaComposeModel.text(node))
            Box(clickable.fillMaxWidth().height(180.dp).border(1.dp, Color.Gray, RoundedCornerShape(4.dp)), contentAlignment = Alignment.Center) {
                Text(src.ifEmpty { spec.kindName })
            }
        }
        DalaProtocol.KIND_CAMERA_PREVIEW -> {
            UnsupportedFallback(node, spec, clickable)
        }
        DalaProtocol.KIND_NATIVE_VIEW -> {
            val handle = DalaComposeModel.scalarLong(node, DalaProtocol.FIELD_VALUE, 0L)
            Box(clickable.size(120.dp).border(1.dp, Color.Gray, RoundedCornerShape(4.dp)), contentAlignment = Alignment.Center) {
                TextButton(onClick = {
                    if (disabled) return@TextButton
                    if (handle > 0) DalaBridge.uiComponentEvent(handle, "tap", "{}")
                    else tap?.invoke()
                }, enabled = !disabled) {
                    Text(DalaComposeModel.text(node).ifEmpty { "Native view" })
                }
            }
        }

        DalaProtocol.KIND_TEXT_FIELD, DalaProtocol.KIND_SEARCH_BAR -> {
            val propValue = DalaComposeModel.selectedValue(node).ifEmpty { DalaComposeModel.text(node) }
            var draft by remember(node.id) { mutableStateOf(propValue) }
            var focused by remember(node.id) { mutableStateOf(false) }
            val change = emitString(node, DalaProtocol.EVENT_CHANGE)
            val submit = emitVoid(node, DalaProtocol.EVENT_SUBMIT)
            val focus = emitVoid(node, DalaProtocol.EVENT_FOCUS)
            val blur = emitVoid(node, DalaProtocol.EVENT_BLUR)
            // Sync programmatic prop updates only when unfocused to preserve active drafts.
            LaunchedEffect(node.id, propValue, focused) {
                if (!focused && draft != propValue) {
                    draft = propValue
                }
            }
            OutlinedTextField(
                value = draft,
                onValueChange = { next ->
                    if (disabled) return@OutlinedTextField
                    if (next == draft) return@OutlinedTextField
                    draft = next
                    change?.invoke(next)
                },
                modifier = base.onFocusChanged {
                    if (it.isFocused == focused) return@onFocusChanged
                    focused = it.isFocused
                    if (disabled) return@onFocusChanged
                    if (it.isFocused) focus?.invoke() else blur?.invoke()
                },
                label = { Text(DalaComposeModel.placeholder(node).ifEmpty { DalaComposeModel.text(node) }) },
                enabled = !disabled,
                singleLine = node.kind == DalaProtocol.KIND_SEARCH_BAR,
                keyboardOptions = KeyboardOptions.Default,
                keyboardActions = KeyboardActions(onDone = { if (!disabled) submit?.invoke() })
            )
        }

        DalaProtocol.KIND_TOGGLE, DalaProtocol.KIND_SWITCH -> {
            val checked = DalaComposeModel.checked(node)
            val change = emitBool(node, DalaProtocol.EVENT_CHANGE)
            Row(base, verticalAlignment = Alignment.CenterVertically) {
                Switch(checked = checked, onCheckedChange = { next -> if (!disabled && next != checked) change?.invoke(next) }, enabled = !disabled)
                Spacer(Modifier.width(8.dp))
                Text(DalaComposeModel.text(node))
            }
        }
        DalaProtocol.KIND_CHECKBOX -> {
            val checked = DalaComposeModel.checked(node)
            val change = emitBool(node, DalaProtocol.EVENT_CHANGE)
            Row(base, verticalAlignment = Alignment.CenterVertically) {
                Checkbox(checked = checked, onCheckedChange = { next -> if (!disabled && next != checked) change?.invoke(next) }, enabled = !disabled)
                Spacer(Modifier.width(8.dp))
                Text(DalaComposeModel.text(node))
            }
        }
        DalaProtocol.KIND_RADIO -> {
            val selected = DalaComposeModel.checked(node)
            val change = emitBool(node, DalaProtocol.EVENT_CHANGE)
            Row(base, verticalAlignment = Alignment.CenterVertically) {
                RadioButton(selected = selected, onClick = { if (!disabled && !selected) change?.invoke(true) }, enabled = !disabled)
                Spacer(Modifier.width(8.dp))
                Text(DalaComposeModel.text(node))
            }
        }
        DalaProtocol.KIND_SLIDER -> {
            val propValue = DalaComposeModel.sliderValue(node).toFloat()
            var draft by remember(node.id) { mutableStateOf(propValue) }
            LaunchedEffect(node.id, propValue) {
                if (draft != propValue) draft = propValue
            }
            val change = emitDouble(node, DalaProtocol.EVENT_CHANGE)
            Column(base) {
                val label = DalaComposeModel.text(node)
                if (label.isNotEmpty()) Text(label)
                Slider(
                    value = draft,
                    onValueChange = { if (!disabled) draft = it },
                    onValueChangeFinished = {
                        if (!disabled && draft.toDouble() != DalaComposeModel.sliderValue(node)) {
                            change?.invoke(draft.toDouble())
                        }
                    },
                    enabled = !disabled
                )
            }
        }
        DalaProtocol.KIND_DROPDOWN_SELECT -> {
            val options = DalaComposeModel.options(node)
            val selected = DalaComposeModel.selectedValue(node)
            var expanded by remember(node.id) { mutableStateOf(false) }
            val selectKind = DalaComposeModel.selectEventKind(node)
            val change = when (selectKind) {
                DalaProtocol.EVENT_SELECT -> emitString(node, DalaProtocol.EVENT_SELECT)
                DalaProtocol.EVENT_CHANGE -> emitString(node, DalaProtocol.EVENT_CHANGE)
                DalaProtocol.EVENT_TAP -> { v: String -> emitVoid(node, DalaProtocol.EVENT_TAP)?.invoke() }
                else -> null
            }
            Column(base) {
                OutlinedButton(onClick = { if (!disabled) expanded = true }, enabled = !disabled) {
                    val selectedLabel = options.firstOrNull { it.value == selected }?.label ?: selected
                    Text(selectedLabel.ifEmpty { DalaComposeModel.placeholder(node).ifEmpty { "Select" } })
                }
                DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
                    options.forEach { option ->
                        DropdownMenuItem(
                            text = { Text(option.label) },
                            onClick = {
                                expanded = false
                                if (!disabled && option.value != selected) change?.invoke(option.value)
                            }
                        )
                    }
                }
            }
        }
        DalaProtocol.KIND_DATE_PICKER -> {
            val context = LocalContext.current
            val cal = Calendar.getInstance()
            val millis = DalaComposeModel.numericValue(node, 0.0)
            if (millis > 0) cal.timeInMillis = (millis * 1000).toLong()
            val change = emitDouble(node, DalaProtocol.EVENT_CHANGE)
            OutlinedButton(onClick = {
                if (disabled) return@OutlinedButton
                DatePickerDialog(
                    context,
                    { _, y, m, d ->
                        val c = Calendar.getInstance()
                        c.set(y, m, d, 0, 0, 0)
                        c.set(Calendar.MILLISECOND, 0)
                        val next = c.timeInMillis / 1000.0
                        if (next != millis) change?.invoke(next)
                    },
                    cal.get(Calendar.YEAR), cal.get(Calendar.MONTH), cal.get(Calendar.DAY_OF_MONTH)
                ).show()
            }, enabled = !disabled, modifier = base) {
                val label = DalaComposeModel.text(node).ifEmpty { "Pick date" }
                Text(if (millis > 0) "$label: ${cal.get(Calendar.YEAR)}-${cal.get(Calendar.MONTH) + 1}-${cal.get(Calendar.DAY_OF_MONTH)}" else label)
            }
        }
        DalaProtocol.KIND_TIME_PICKER -> {
            val context = LocalContext.current
            val cal = Calendar.getInstance()
            val millis = DalaComposeModel.numericValue(node, 0.0)
            if (millis > 0) cal.timeInMillis = (millis * 1000).toLong()
            val change = emitDouble(node, DalaProtocol.EVENT_CHANGE)
            OutlinedButton(onClick = {
                if (disabled) return@OutlinedButton
                TimePickerDialog(
                    context,
                    { _, h, min ->
                        val c = Calendar.getInstance()
                        c.set(Calendar.HOUR_OF_DAY, h)
                        c.set(Calendar.MINUTE, min)
                        c.set(Calendar.SECOND, 0)
                        c.set(Calendar.MILLISECOND, 0)
                        val next = c.timeInMillis / 1000.0
                        if (next != millis) change?.invoke(next)
                    },
                    cal.get(Calendar.HOUR_OF_DAY), cal.get(Calendar.MINUTE), true
                ).show()
            }, enabled = !disabled, modifier = base) {
                val label = DalaComposeModel.text(node).ifEmpty { "Pick time" }
                Text(if (millis > 0) "$label: ${cal.get(Calendar.HOUR_OF_DAY)}:${cal.get(Calendar.MINUTE).toString().padStart(2, '0')}" else label)
            }
        }

        DalaProtocol.KIND_SEGMENTED_BUTTON, DalaProtocol.KIND_TAB_BAR, DalaProtocol.KIND_NAV_BAR,
        DalaProtocol.KIND_APP_BAR, DalaProtocol.KIND_NAV_RAIL, DalaProtocol.KIND_NAV_DRAWER -> {
            val options = DalaComposeModel.options(node)
            val selected = DalaComposeModel.selectedValue(node)
            val selectedIndex = DalaComposeModel.selectedIndex(node)
            val change = emitString(node, DalaProtocol.EVENT_CHANGE)
                ?: emitString(node, DalaProtocol.EVENT_SELECT)
                ?: emitDouble(node, DalaProtocol.EVENT_CHANGE)?.let { dbl -> { v: String -> v.toDoubleOrNull()?.let { dbl(it) } } }
            Column(clickable) {
                val title = DalaComposeModel.text(node)
                if (title.isNotEmpty()) Text(title, fontWeight = FontWeight.SemiBold)
                if (options.isNotEmpty()) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        options.forEachIndexed { index, option ->
                            val isSelected = option.value == selected || (selected.isEmpty() && index == selectedIndex)
                            if (isSelected) {
                                Button(onClick = {}, enabled = !disabled) { Text(option.label) }
                            } else {
                                OutlinedButton(onClick = { if (!disabled) change?.invoke(option.value) }, enabled = !disabled) { Text(option.label) }
                            }
                        }
                    }
                } else {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        node.children.forEachIndexed { index, child ->
                            val isSelected = index == selectedIndex
                            val childTap = emitVoid(child, DalaProtocol.EVENT_TAP)
                            val childSelect = emitString(child, DalaProtocol.EVENT_SELECT)
                            val label = DalaComposeModel.text(child).ifEmpty { "Item ${index + 1}" }
                            val onClick: () -> Unit = {
                                if (!disabled) {
                                    when {
                                        childSelect != null -> childSelect(label)
                                        childTap != null -> childTap()
                                        change != null -> change(index.toString())
                                        else -> {}
                                    }
                                }
                            }
                            if (isSelected) Button(onClick = onClick, enabled = !disabled) { Text(label) }
                            else OutlinedButton(onClick = onClick, enabled = !disabled) { Text(label) }
                        }
                    }
                }
            }
        }

        DalaProtocol.KIND_LIST, DalaProtocol.KIND_LIST_ITEM, DalaProtocol.KIND_CAROUSEL,
        DalaProtocol.KIND_PAGER, DalaProtocol.KIND_MENU, DalaProtocol.KIND_SWIPE_ACTIONS, DalaProtocol.KIND_STEPPER -> {
            Column(clickable) {
                val title = DalaComposeModel.text(node)
                if (title.isNotEmpty()) Text(title, fontWeight = FontWeight.SemiBold)
                DalaChildren(node.children)
            }
        }

        else -> {
            UnsupportedFallback(node, spec, clickable)
        }
    }
}
