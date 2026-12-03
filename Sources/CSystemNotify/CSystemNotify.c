#include "CSystemNotify.h"
#include <notify.h>

uint32_t MSNotifyPost(const char *name) { return notify_post(name); }

uint32_t MSNotifyRegisterDispatch(const char *name, int *outToken,
                                  dispatch_queue_t queue,
                                  void (^handler)(int token)) {
  return notify_register_dispatch(name, outToken, queue, handler);
}

uint32_t MSNotifyCancel(int token) { return notify_cancel(token); }

uint32_t MSNotifyReadState(const char *name, uint64_t *outState) {
  int token = 0;
  uint32_t status = notify_register_check(name, &token);
  if (status != NOTIFY_STATUS_OK) { return status; }
  status = notify_get_state(token, outState);
  notify_cancel(token);
  return status;
}
