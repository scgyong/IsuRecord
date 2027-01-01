LOCAL_PATH := $(call my-dir)
include $(CLEAR_VARS)
LOCAL_MODULE := score_panel
LOCAL_SRC_FILES := ScorePanelJni.cpp ../../../../../shared/score/ScorePanel.cpp
LOCAL_C_INCLUDES := $(LOCAL_PATH)/../../../../../shared/score
LOCAL_CPPFLAGS := -std=c++17 -O3 -fvisibility=hidden -fno-exceptions -fno-rtti
LOCAL_LDLIBS := -ljnigraphics
include $(BUILD_SHARED_LIBRARY)
