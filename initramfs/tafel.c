/* Malt grosse Schrift direkt in den Framebuffer, mittig und mit Zeilenumbruch.
 * tafel [GROESSE:TEXT | !GROESSE:TEXT (farbig) | A:PROZENT (Akku) | L:PIXEL (Luft)] ...
 * Nimmt der Textkonsole den Bildschirm ab, "tafel text" gibt ihn zurueck.
 * TAFEL_PPM=1 schreibt zum Testen ein Bild 1200x2000 nach stdout. */
#include <fcntl.h>
#include <linux/fb.h>
#include <linux/kd.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>
#include "schrift.h"
static uint32_t *px; static int W, H;
static void rect(int x, int y, int w, int h, uint32_t c)
{
	for (int j = y < 0 ? 0 : y; j < y + h && j < H; j++)
		for (int i = x < 0 ? 0 : x; i < x + w && i < W; i++) px[(long)j * W + i] = c;
}
static int naechstes(const char **s)
{
	unsigned char a = *(*s)++;
	if (a < 0x80) return a;
	if ((a & 0xe0) == 0xc0 && **s) return (a & 0x1f) << 6 | (*(*s)++ & 0x3f);
	return '?';
}
static int laenge(const char *s, const char *e) { int n = 0; while (s < e) { naechstes(&s); n++; } return n; }
static void zeile(const char *s, const char *e, int y, int k, uint32_t c)
{
	int x = (W - laenge(s, e) * GW * k) / 2;
	for (; s < e; x += GW * k) {
		int u = naechstes(&s), g = -1;
		for (int i = 0; i < GN; i++) if (gc[i] == u) g = i;
		if (g < 0) continue;
		for (int r = 0; r < GH; r++) for (int b = 0; b < GW; b++)
			if (gb[g][r * ((GW + 7) / 8) + b / 8] >> (7 - b % 8) & 1) rect(x + b * k, y + r * k, k, k, c);
	}
}
/* Zeichnet (oder misst nur) einen Text mit Umbruch an Leerzeichen, liefert die Hoehe */
static int text(const char *s, int y, int k, uint32_t c, int malen)
{
	int max = (W - 80) / (GW * k), h = 0;
	if (max < 1) max = 1;
	while (*s) {
		const char *p = s, *e = s, *luecke = NULL; int n = 0;
		while (*p && n < max) { if (*p == ' ') luecke = p; naechstes(&p); n++; e = p; }
		if (*p && *p != ' ' && luecke && luecke > s) e = luecke;
		if (malen) zeile(s, e, y + h, k, c);
		h += GH * k * 5 / 4; s = e; while (*s == ' ') s++;
	}
	return h;
}
static int akku(int p, int y, int malen)
{
	int w = W / 2, h = w * 9 / 20, d = w / 40, x = (W - w) / 2;
	uint32_t c = p < 15 ? 0xe05050 : p < 40 ? 0xe0b040 : 0x50c878;
	if (!malen) return h + h / 5;
	rect(x, y, w, h, 0xd0d4da); rect(x + w, y + h / 3, w / 18, h / 3, 0xd0d4da); rect(x + d, y + d, w - 2 * d, h - 2 * d, 0x14181e);
	if (p > 100) p = 100;
	if (p > 0) rect(x + 2 * d, y + 2 * d, (w - 4 * d) * p / 100, h - 4 * d, c);
	return h + h / 5;
}
static int alles(int n, char **a, int y, int malen)
{
	int h = 0;
	for (int i = 1; i < n; i++) {
		char *s = a[i]; int farbe = *s == '!';
		s += farbe;
		char *t = strchr(s, ':');
		if (!t) continue;
		if (*s == 'A') h += akku(atoi(t + 1), y + h, malen);
		else if (*s == 'L') h += atoi(t + 1);
		else { int k = atoi(s); h += text(t + 1, y + h, k < 1 ? 1 : k > 12 ? 12 : k, farbe ? 0x5ab0ff : 0xf0f2f5, malen); }
	}
	return h;
}
int main(int n, char **a)
{
	struct fb_var_screeninfo v; struct fb_fix_screeninfo f; int fd = -1, ppm = getenv("TAFEL_PPM") != NULL;
	int tty = ppm ? -1 : open("/dev/tty0", O_RDWR | O_NOCTTY);
	if (n == 2 && !strcmp(a[1], "text")) return tty < 0 || ioctl(tty, KDSETMODE, KD_TEXT);
	if (ppm) { W = 1200; H = 2000; }
	else {
		fd = open("/dev/fb0", O_RDWR);
		if (fd < 0 || ioctl(fd, FBIOGET_VSCREENINFO, &v) || ioctl(fd, FBIOGET_FSCREENINFO, &f) || (v.bits_per_pixel != 32 && v.bits_per_pixel != 16)) return 1;
		W = v.xres; H = v.yres;
	}
	if (W < 100 || H < 100 || !(px = malloc((size_t)W * H * 4))) return 1;
	rect(0, 0, W, H, 0x14181e);
	int h = alles(n, a, 0, 0); alles(n, a, h < H ? (H - h) * 2 / 5 : 0, 1);
	if (ppm) { printf("P6\n%d %d\n255\n", W, H); for (long i = 0; i < (long)W * H; i++) { putchar(px[i] >> 16 & 255); putchar(px[i] >> 8 & 255); putchar(px[i] & 255); } return 0; }
	int bp = v.bits_per_pixel / 8; unsigned char *z = calloc(1, f.line_length);
	if (!z || f.line_length < (unsigned)W * bp) return 1;
	if (tty >= 0) ioctl(tty, KDSETMODE, KD_GRAPHICS);
	/* wie unl0kr direkt in den Bildspeicher, write() kommt nicht bei jedem Treiber an */
	size_t gr = f.smem_len ? f.smem_len : (size_t)f.line_length * v.yres_virtual;
	unsigned char *bild = mmap(NULL, gr, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	/* zweimal, falls die Konsole im selben Moment noch etwas loescht */
	v.activate = FB_ACTIVATE_NOW | FB_ACTIVATE_FORCE;
	for (int mal = 0; mal < 2; mal++, ioctl(fd, FBIOPUT_VSCREENINFO, &v), usleep(200000)) for (int y = 0; y < H; y++) {
		for (int x = 0; x < W; x++) {
			uint32_t c = px[(long)y * W + x];
			uint32_t o = (c >> 16 & 255) >> (8 - v.red.length) << v.red.offset | (c >> 8 & 255) >> (8 - v.green.length) << v.green.offset | (c & 255) >> (8 - v.blue.length) << v.blue.offset;
			if (v.transp.length) o |= ((1u << v.transp.length) - 1) << v.transp.offset;
			if (bp == 4) memcpy(z + x * 4, &o, 4); else { uint16_t q = o; memcpy(z + x * 2, &q, 2); }
		}
		off_t o = (off_t)(y + v.yoffset) * f.line_length + v.xoffset * bp;
		if (bild != MAP_FAILED && (size_t)o + W * bp <= gr) memcpy(bild + o, z, W * bp);
		else if (pwrite(fd, z, W * bp, o) != W * bp) return 1;
	}
	return 0;
}
