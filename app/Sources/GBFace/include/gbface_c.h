// 设备表情引擎（superbot gb_face.cc，原样拷来）的 C 接口，给 Swift 用。说明见 ../README.md
#pragma once
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 载入 gbface.bin（指针要一直有效）。成功返回 1
int gbf_load(const uint8_t* data, size_t size);
/// 新建 / 释放一个播放器（每个画面一个）
void* gbf_new(void);
void gbf_free(void* p);
/// 设状态（序号同 gb_face.h S：0 idle、1 listening、2 thinking …）。now = 秒
void gbf_set(void* p, int state, float now);
/// 画一帧到 RGBA 缓冲区（size×size，每像素 4 字节）。bg / eye = 0xRRGGBB
void gbf_draw(void* p, float now, int size, uint8_t* rgba, uint32_t bg, uint32_t eye);

#ifdef __cplusplus
}
#endif
