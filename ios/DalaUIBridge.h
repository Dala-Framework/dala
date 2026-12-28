// DalaUIBridge.h — single C ABI declaration for native-to-BEAM UI events.
// Implemented in native/dala_nif/src/ffi.rs.

#ifndef DALA_UI_BRIDGE_H
#define DALA_UI_BRIDGE_H

#include <stdint.h>

void dala_ui_event_void(uint64_t reg_id, uint8_t kind);
void dala_ui_event_string(uint64_t reg_id, uint8_t kind, const char *utf8);
void dala_ui_event_bool(uint64_t reg_id, uint8_t kind, int value);
void dala_ui_event_double(uint64_t reg_id, uint8_t kind, double value);
void dala_ui_event_json(uint64_t reg_id, uint8_t kind, const char *json);
void dala_ui_component_event(uint64_t handle, const char *event, const char *payload_json);

#endif /* DALA_UI_BRIDGE_H */
