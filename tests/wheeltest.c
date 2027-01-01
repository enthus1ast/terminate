// Minimal SDL3 wheel-event logger with visible feedback: the window shows
// the event count, the last raw delta and a marker that moves with the
// accumulated scroll, so touchpad stutters can be seen as they happen.
//   cc -O2 tests/wheeltest.c -o build/wheeltest -lSDL3 -lSDL3_ttf
// It also appends every event to /tmp/wheel.log.
#include <SDL3/SDL.h>
#include <SDL3_ttf/SDL_ttf.h>
#include <stdio.h>
#include <string.h>

static FILE *logf;

static void logline(SDL_Event *e) {
    fprintf(logf, "%llu x=%.2f y=%.2f dir=%d intx=%d inty=%d\n",
            (unsigned long long)e->wheel.timestamp,
            e->wheel.x, e->wheel.y, (int)e->wheel.direction,
            e->wheel.integer_x, e->wheel.integer_y);
    fflush(logf);
}

int main(int argc, char **argv) {
    (void)argc; (void)argv;
    logf = fopen("/tmp/wheel.log", "w");
    if (!logf) { perror("/tmp/wheel.log"); return 1; }
    if (!SDL_Init(SDL_INIT_VIDEO) || !TTF_Init()) {
        SDL_Log("init failed: %s", SDL_GetError());
        return 1;
    }
    SDL_Window *w = SDL_CreateWindow("wheeltest", 640, 400, 0);
    SDL_Renderer *r = SDL_CreateRenderer(w, NULL);
    if (!w || !r) { SDL_Log("window: %s", SDL_GetError()); return 1; }

    // font: first DejaVuSans-ish TTF we can find
    const char *fontpaths[] = {
        "/usr/share/fonts/Adwaita/AdwaitaSans-Regular.ttf",
        "/usr/share/fonts/TTF/DejaVuSansMono.ttf",
        "/usr/share/fonts/dejavu/DejaVuSansMono.ttf",
        "/usr/share/fonts/TTF/DejaVuSans.ttf",
        NULL };
    TTF_Font *font = NULL;
    for (int i = 0; fontpaths[i] && !font; ++i)
        font = TTF_OpenFont(fontpaths[i], 18);
    if (!font) SDL_Log("no font: %s", SDL_GetError());

    long count = 0;
    double lastdy = 0, cum = 0;
    Uint64 lastts = 0, maxgap = 0;
    bool running = true;
    while (running) {
        SDL_Event e;
        while (SDL_PollEvent(&e)) {
            if (e.type == SDL_EVENT_QUIT) running = false;
            else if (e.type == SDL_EVENT_MOUSE_WHEEL) {
                count++;
                lastdy = e.wheel.y;
                cum += e.wheel.y;
                if (lastts && e.wheel.timestamp - lastts > maxgap)
                    maxgap = e.wheel.timestamp - lastts;
                lastts = e.wheel.timestamp;
                logline(&e);
            }
        }
        SDL_SetRenderDrawColor(r, 20, 20, 24, 255);
        SDL_RenderClear(r);
        // marker: 1 px of accumulated scroll = 1 px on screen, centred
        int my = 200 - (int)cum;
        if (my < 10) my = 10; else if (my > 390) my = 390;
        SDL_SetRenderDrawColor(r, 80, 200, 120, 255);
        SDL_FRect marker = { 0, (float)my - 1, 640, 3 };
        SDL_RenderFillRect(r, &marker);
        SDL_SetRenderDrawColor(r, 200, 200, 200, 255);
        SDL_FRect line = { 0, 199, 640, 1 };
        SDL_RenderFillRect(r, &line);
        if (font) {
            char buf[256];
            SDL_Surface *s;
            SDL_Color white = { 230, 230, 230, 255 };
            SDL_SetRenderDrawColor(r, 20, 20, 24, 255);
            SDL_RenderClear(r); // redraw base under text
            SDL_SetRenderDrawColor(r, 80, 200, 120, 255);
            SDL_RenderFillRect(r, &marker);
            SDL_SetRenderDrawColor(r, 200, 200, 200, 255);
            SDL_RenderFillRect(r, &line);
            snprintf(buf, sizeof buf, "events: %ld   last dy: %.2f   accumulated: %.1f",
                     count, lastdy, cum);
            s = TTF_RenderText_Shaded(font, buf, 0, white, (SDL_Color){20,20,24,255});
            if (s) {
                SDL_Texture *t = SDL_CreateTextureFromSurface(r, s);
                SDL_RenderTexture(r, t, NULL, &(SDL_FRect){10, 10, (float)s->w, (float)s->h});
                SDL_DestroyTexture(t); SDL_DestroySurface(s);
            }
            snprintf(buf, sizeof buf, "longest gap between events: %llu ms",
                     (unsigned long long)(maxgap / 1000000));
            s = TTF_RenderText_Shaded(font, buf, 0, white, (SDL_Color){20,20,24,255});
            if (s) {
                SDL_Texture *t = SDL_CreateTextureFromSurface(r, s);
                SDL_RenderTexture(r, t, NULL, &(SDL_FRect){10, 40, (float)s->w, (float)s->h});
                SDL_DestroyTexture(t); SDL_DestroySurface(s);
            }
            const char *hint = "scroll with the touchpad - the green marker follows it";
            s = TTF_RenderText_Shaded(font, hint, 0, white, (SDL_Color){20,20,24,255});
            if (s) {
                SDL_Texture *t = SDL_CreateTextureFromSurface(r, s);
                SDL_RenderTexture(r, t, NULL, &(SDL_FRect){10, 360, (float)s->w, (float)s->h});
                SDL_DestroyTexture(t); SDL_DestroySurface(s);
            }
        }
        SDL_RenderPresent(r);
        SDL_Delay(4);
    }
    fclose(logf);
    SDL_DestroyWindow(w);
    SDL_Quit();
    return 0;
}