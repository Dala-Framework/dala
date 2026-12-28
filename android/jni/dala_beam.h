#ifndef DALA_BEAM_H
#define DALA_BEAM_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

void dala_set_java_vm(void *vm);
void dala_ui_cache_class(void *env, const char *bridge_class);
void dala_init_bridge(void *env, void *activity);
void dala_start_beam(const char *app_module);

void dala_ui_event_void(uint64_t reg_id, uint8_t kind);
void dala_ui_event_string(uint64_t reg_id, uint8_t kind, const char *utf8);
void dala_ui_event_bool(uint64_t reg_id, uint8_t kind, int value);
void dala_ui_event_double(uint64_t reg_id, uint8_t kind, double value);
void dala_ui_event_json(uint64_t reg_id, uint8_t kind, const char *json);
void dala_handle_back(void);
void dala_send_color_scheme_changed(const char *scheme);

void dala_deliver_atom2(long long pid, const char *a1, const char *a2);
void dala_deliver_atom3(long long pid, const char *a1, const char *a2, const char *a3);
void dala_deliver_location(long long pid, double lat, double lon, double acc, double alt);
void dala_deliver_motion(long long pid, double ax, double ay, double az,
                         double gx, double gy, double gz, long long ts);
void dala_deliver_file_result(long long pid, const char *event, const char *sub,
                              const char *json_items);
void dala_deliver_push_token(long long pid, const char *token);
void dala_deliver_notification(long long pid, const char *json);
void dala_set_launch_notification(const char *json);
void dala_deliver_webview_message(long long pid, const char *json);
void dala_deliver_webview_blocked(long long pid, const char *url);
void dala_deliver_alert_action(const char *action);
void dala_ui_component_event(uint64_t handle, const char *event, const char *payload_json);

#ifdef __cplusplus
}
#endif

#endif
