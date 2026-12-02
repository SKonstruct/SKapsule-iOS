#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <sys/file.h>
#include <unistd.h>

#include "jni.h"

JNIEXPORT jintArray JNICALL Java_java_util_prefs_FileSystemPreferences_lockFile0(JNIEnv *env, jclass cls,
                                                                                 jstring pathObj, jint perm,
                                                                                 jboolean shared) {
    jintArray arr = (*env)->NewIntArray(env, 2);
    if (!arr) return NULL;
    jint result[2] = {0, EINVAL};  // result[0] is the lock handle, 0 meaning none; result[1] the errno
    const char *path = pathObj ? (*env)->GetStringUTFChars(env, pathObj, NULL) : NULL;
    if (path) {
        int fd = open(path, O_RDWR | O_CREAT, perm);
        (*env)->ReleaseStringUTFChars(env, pathObj, path);
        if (fd < 0) {
            result[1] = errno;
        } else if (flock(fd, (shared ? LOCK_SH : LOCK_EX) | LOCK_NB) != 0) {
            // Non-blocking, as the JDK's own: Java retries on EAGAIN, and a held lock must not hand back a handle.
            result[1] = errno;
            close(fd);
        } else {
            result[0] = fd;
            result[1] = 0;
        }
    }
    (*env)->SetIntArrayRegion(env, arr, 0, 2, result);
    return arr;
}

// unlockFile0
JNIEXPORT jint JNICALL Java_java_util_prefs_FileSystemPreferences_unlockFile0(JNIEnv *env, jclass cls,
                                                                              jint lockHandle) {
    if (lockHandle > 0) {
        flock(lockHandle, LOCK_UN);
        close(lockHandle);
    }
    return 0;
}

// chmod — set file permissions (no-op on iOS)
JNIEXPORT jint JNICALL Java_java_util_prefs_FileSystemPreferences_chmod(JNIEnv *env, jclass cls, jstring path,
                                                                        jint mode) {
    return 0;
}
