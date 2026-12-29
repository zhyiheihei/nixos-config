#include <android/hardware_buffer.h>
#include <android/hardware_buffer_jni.h>
#include <errno.h>
#include <poll.h>
#include <sys/socket.h>
#include <string.h>
#include <unistd.h>
#include "protocol.h"

struct gbm_handle {
    int version, fds, ints, prime_fd;
    uint32_t magic, api, width, height, format, usage, stride, owner;
    uint64_t modifier, reserved;
};

extern const struct gbm_handle *AHardwareBuffer_getNativeHandle(const AHardwareBuffer *);

JNIEXPORT jint JNICALL Java_VenusDisplay_sendFrame(JNIEnv *env, jclass cls, jobject buffer, jint id, jint rotation) {
    AHardwareBuffer *b = AHardwareBuffer_fromHardwareBuffer(env, buffer);
    if (!b) return EINVAL;
    const struct gbm_handle *h = AHardwareBuffer_getNativeHandle(b);
    AHardwareBuffer_Desc desc = {0};
    AHardwareBuffer_describe(b, &desc);
    if (!h || h->fds < 1 || h->prime_fd < 0) return EPROTO;
    if (desc.format != AHARDWAREBUFFER_FORMAT_R8G8B8A8_UNORM &&
        desc.format != AHARDWAREBUFFER_FORMAT_R8G8B8X8_UNORM) return EPROTO;
    uint32_t format = desc.format == AHARDWAREBUFFER_FORMAT_R8G8B8X8_UNORM ? 2 : 1;
    // AHardwareBuffer_Desc.stride is in pixels for RGBA_8888/RGBX_8888.
    struct frame frame = {id, desc.width, desc.height, desc.stride * 4, format, rotation, 0};
    struct iovec iov = {&frame, sizeof frame};
    union { struct cmsghdr align; char data[CMSG_SPACE(sizeof(int))]; } ctl = {0};
    struct msghdr msg = {.msg_iov = &iov, .msg_iovlen = 1, .msg_control = ctl.data, .msg_controllen = sizeof ctl};
    struct cmsghdr *c = CMSG_FIRSTHDR(&msg);
    c->cmsg_level = SOL_SOCKET;
    c->cmsg_type = SCM_RIGHTS;
    c->cmsg_len = CMSG_LEN(sizeof(int));
    memcpy(CMSG_DATA(c), &h->prime_fd, sizeof(int));
    return TEMP_FAILURE_RETRY(sendmsg(3, &msg, MSG_NOSIGNAL)) == sizeof frame ? 0 : errno;
}

JNIEXPORT jint JNICALL Java_VenusDisplay_waitFence(JNIEnv *env, jclass cls, jint fd, jint timeout) {
    struct pollfd pfd = {.fd = fd, .events = POLLIN};
    int r = poll(&pfd, 1, timeout);
    return r > 0 && (pfd.revents & POLLIN) ? 0 : -1;
}

JNIEXPORT jboolean JNICALL Java_VenusDisplay_receive(JNIEnv *env, jclass cls, jintArray data) {
    struct event e;
    if (TEMP_FAILURE_RETRY(recv(3, &e, sizeof e, 0)) != sizeof e) return JNI_FALSE;
    (*env)->SetIntArrayRegion(env, data, 0, 4, (const jint[]){e.type, e.id, e.x, e.y});
    return JNI_TRUE;
}
