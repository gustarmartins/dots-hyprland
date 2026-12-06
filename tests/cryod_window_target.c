/* Exercise the release's actual focus decoder and Performance target matcher.
 * Only a disposable child process is observed. No daemon, cgroup or sysfs writes. */
#include "emergency_native.h"
#include "focus_session.h"
#include "focus_performance.h"
#include <assert.h>
#include <sys/wait.h>

static pid_t target;

static int private_publish(const char *directory, const char *name, struct json_object *status) {
    (void)directory; (void)name; (void)status;
    return 0;
}

static void snapshot(struct focus_session *session, unsigned sequence, const int *addresses,
                     size_t count, bool fallback) {
    struct em_identity identity;
    assert(em_read_process_mode(target, getuid(), &identity, true));
    char message[512];
    snprintf(message, sizeof(message),
             "{\"version\":1,\"enabled\":true,\"epoch\":1,\"sequence\":%u,"
             "\"sent_ms\":%llu,\"sent_boottime_ms\":%llu,\"session\":\"test\","
             "\"session_state\":{\"known\":true,\"active\":true,\"idle\":false,\"locked\":false}}",
             sequence, (unsigned long long)em_clock(), (unsigned long long)focus_boottime());
    struct json_object *packet=json_tokener_parse(message), *windows=json_object_new_array();
    if(fallback)json_object_object_add(packet,"producer",json_object_new_string("hyprland-fallback"));
    json_object_object_add(packet,"windows",windows);
    for(size_t i=0;i<count;i++) {
        snprintf(message,sizeof(message),
                 "{\"app_id\":\"fixture\",\"pid\":%d,\"start_ticks\":%llu,\"address\":%d,"
                 "\"monitor\":0,\"workspace\":1,\"focused\":%s,\"visible\":true,\"fullscreen\":false}",
                 target,(unsigned long long)identity.sample.identity.start_ticks,addresses[i],
                 i==0 ? "true" : "false");
        json_object_array_add(windows,json_tokener_parse(message));
    }
    assert(!focus_accept_snapshot(session,packet,em_clock()));
    json_object_put(packet);
}

int main(void) {
    int lifetime[2];
    assert(pipe(lifetime)==0);
    target=fork();
    assert(target>=0);
    if(target==0) {
        char byte;
        close(lifetime[1]);
        _exit(read(lifetime[0],&byte,1)==0 ? 0 : 1);
    }
    close(lifetime[0]);
    struct focus_session *s=calloc(1,sizeof(*s));
    assert(s);
    s->enabled=true;
    s->peer=3;
    s->uid=getuid();
    s->publish=private_publish;
    const int both[]={11,22}, swapped[]={22,11};
    snapshot(s,1,both,2,false);
    assert(!s->history_source_verified && !s->windows[0].focused_since_ms);
    struct focus_performance owner={.generation=99};
    struct json_object *pin=json_tokener_parse("{\"app\":\"fixture\",\"first\":1,\"slot\":2,\"epoch\":1,\"generation\":99}");
    json_object_object_add(pin,"pid",json_object_new_int(target));
    json_object_object_add(pin,"birth",json_object_new_uint64(s->windows[1].identity.sample.identity.start_ticks));
    assert(fp_match_target(&owner,s,pin)==&s->windows[1]);
    snapshot(s,2,swapped,2,false);
    assert(fp_match_target(&owner,s,pin)==&s->windows[0]);
    strcpy(s->windows[1].app_id,"another-app");
    assert(!fp_match_target(&owner,s,pin) && !strcmp(owner.reason,"selected-scope-shared"));
    snapshot(s,3,both,1,false);
    assert(!fp_match_target(&owner,s,pin));
    snapshot(s,4,both,2,false);
    assert(!fp_match_target(&owner,s,pin) && !strcmp(owner.reason,"selected-window-gone"));
    json_object_object_add(pin,"first",json_object_new_int(4));
    assert(fp_match_target(&owner,s,pin)==&s->windows[1]);
    snapshot(s,6,both,2,false); /* missed inventory */
    assert(!fp_match_target(&owner,s,pin));
    json_object_object_add(pin,"first",json_object_new_int(6));
    assert(fp_match_target(&owner,s,pin)==&s->windows[1]);
    snapshot(s,7,both,2,true); /* replacement publisher */
    assert(s->history_source_verified && !fp_match_target(&owner,s,pin));
    json_object_put(pin);
    free(s);
    close(lifetime[1]);
    int status;
    assert(waitpid(target,&status,0)==target && WIFEXITED(status) && WEXITSTATUS(status)==0);
    puts("PASS: window reorder, shared scope, exit and address reuse, missing inventory, publisher change, legacy focus history");
    return 0;
}
