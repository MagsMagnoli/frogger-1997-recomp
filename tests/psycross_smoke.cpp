#include <SDL.h>
#include <AL/alc.h>
#include <OpenGL/gl3.h>
#include <cstdio>
#include "PsyX/util/timer.h"
#include "psx/libgte.h"
#include "psx/libgpu.h"

int main()
{
    POLY_F3 first = {}, second = {};
    setaddr(&first, &second);
    setlen(&first, 4);
    if (nextPrim(&first) != &second || getlen(&first) != 4)
        return 1;

    timerCtx_t timer;
    Util_InitHPCTimer(&timer);
    SDL_SetMainReady();
    if (SDL_Init(SDL_INIT_VIDEO) != 0) {
        fprintf(stderr, "SDL: %s\n", SDL_GetError());
        return 2;
    }
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_MAJOR_VERSION, 4);
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_MINOR_VERSION, 1);
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_PROFILE_MASK, SDL_GL_CONTEXT_PROFILE_CORE);
    SDL_Window *window = SDL_CreateWindow("PsyCross test", 0, 0, 64, 64,
                                          SDL_WINDOW_OPENGL | SDL_WINDOW_HIDDEN);
    SDL_GLContext gl = window ? SDL_GL_CreateContext(window) : nullptr;
    if (!gl) {
        fprintf(stderr, "OpenGL: %s\n", SDL_GetError());
        return 3;
    }
    printf("GL %s\n", glGetString(GL_VERSION));
    glClearColor(1, 0, 0, 1);
    glClear(GL_COLOR_BUFFER_BIT);
    unsigned char pixel[4] = {};
    glReadPixels(0, 0, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, pixel);
    SDL_GL_DeleteContext(gl);
    SDL_DestroyWindow(window);
    SDL_Quit();
    if (pixel[0] != 255 || pixel[1] || pixel[2])
        return 4;

    ALCdevice *device = alcOpenDevice(nullptr);
    ALCcontext *audio = device ? alcCreateContext(device, nullptr) : nullptr;
    if (!audio) {
        fprintf(stderr, "OpenAL context creation failed\n");
        return 5;
    }
    alcDestroyContext(audio);
    alcCloseDevice(device);
    return Util_GetHPCTime(&timer, 0) > 0 ? 0 : 6;
}
