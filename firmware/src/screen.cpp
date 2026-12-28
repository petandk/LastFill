#include "screen.h"

#include <Adafruit_GFX.h>
#include <Adafruit_ST7735.h>
#include <Arduino.h>
#include <SPI.h>
#include <U8g2_for_Adafruit_GFX.h>

#include "config.h"
#include "usb_probe.h"

struct Texts {
  const char *caps, *ready, *readySub, *noPhoneSub, *pinSub, *linked, *linkedSub, *typing, *done, *wiped, *stopped, *hold, *holdSub;
  const char *errors[9];
};

static const Texts kTexts[] = {
    {"MAYÚS", "LISTO", "Esperando al móvil", "Mantén el botón 5 s", "Escribe el PIN en el móvil", "CONECTADO",
     "Conexión cifrada", "ENVIANDO", "HECHO 100%", "Memoria borrada", "DETENIDO", "OLVIDAR", "Suelta para cancelar",
     {"", "Mensaje no válido", "Datos dañados", "El móvil no responde", "Carácter no válido", "Mayús no cambia",
      "Ocupado", "USB no preparado", "Teclado no incluido"}},
    {"CAPS", "READY", "Waiting for phone", "Hold the button 5 s", "Enter PIN on phone", "LINKED", "Encrypted link",
     "TYPING", "DONE 100%", "Memory wiped", "STOPPED", "FORGET", "Release to cancel",
     {"", "Bad message", "Damaged data", "Phone not answering", "Unsupported char", "Caps Lock stuck", "Busy",
      "USB not ready", "Layout not included"}},
    {"CAPS", "ГОТОВ", "Ожидание телефона", "Держите кнопку 5 с", "Введите PIN на тел.", "СВЯЗЬ",
     "Шифрование включено", "ВВОД", "ГОТОВО 100%", "Память очищена", "СТОП", "СБРОС", "Отпустите для отмены",
     {"", "Неверные данные", "Данные повреждены", "Телефон не отвечает", "Символ не поддерж.", "Caps не меняется",
      "Занято", "USB не готов", "Нет раскладки"}},
};

struct Rgb {
  uint8_t r, g, b;
};
struct Colors {
  Rgb text, light;  // same colour, adjusted to how the LED looks
};

static Colors colorsFor(View view) {
  switch (view) {
    case View::Pin:
    case View::Stopped: return {{245, 158, 11}, {255, 110, 0}};
    case View::Connected: return {{59, 130, 246}, {0, 60, 255}};
    case View::Typing:
    case View::Done: return {{34, 197, 94}, {0, 255, 30}};
    case View::Holding:
    case View::Error: return {{244, 63, 94}, {255, 0, 10}};
    default: return {{226, 232, 240}, {200, 200, 200}};
  }
}

static uint16_t rgb565(Rgb c) { return ((c.r & 0xF8) << 8) | ((c.g & 0xFC) << 3) | (c.b >> 3); }

static SPIClass tftSpi(HSPI);
static Adafruit_ST7735 tft(&tftSpi, PIN_TFT_CS, PIN_TFT_DC, PIN_TFT_RST);
static GFXcanvas16 canvas(160, 80);  // draw here, then show it at once: no flicker
static U8G2_FOR_ADAFRUIT_GFX fonts;

static void sendLedByte(uint8_t value) {
  for (int bit = 7; bit >= 0; bit--) {
    digitalWrite(PIN_LED_DATA, (value >> bit) & 1);
    digitalWrite(PIN_LED_CLOCK, HIGH);
    digitalWrite(PIN_LED_CLOCK, LOW);
  }
}

static void setLed(Rgb c, float level) {
  for (int i = 0; i < 4; i++) sendLedByte(0x00);
  sendLedByte(0xE0 | 4);
  sendLedByte(c.b * level);
  sendLedByte(c.g * level);
  sendLedByte(c.r * level);
  for (int i = 0; i < 4; i++) sendLedByte(0xFF);
}

void screenBegin() {
  pinMode(PIN_LED_DATA, OUTPUT);
  pinMode(PIN_LED_CLOCK, OUTPUT);
  tftSpi.begin(PIN_TFT_SCLK, -1, PIN_TFT_MOSI, PIN_TFT_CS);
  tft.initR(INITR_MINI160x80_PLUGIN);
  tft.setRotation(1);
  tft.fillScreen(ST77XX_BLACK);
  fonts.begin(canvas);
  fonts.setFontMode(1);
  ledcAttach(PIN_TFT_BACKLIGHT, 5000, 8);
  screenDim(false);
}

void screenDim(bool dim) { ledcWrite(PIN_TFT_BACKLIGHT, dim ? 240 : 0); }  // active LOW

static void text(int x, int y, Rgb color, const char *s) {
  fonts.setForegroundColor(rgb565(color));
  fonts.drawUTF8(x, y, s);
}

static void textRight(int right, int y, Rgb color, const char *s) { text(right - fonts.getUTF8Width(s), y, color, s); }

/// Raw USB numbers, to learn from computers whose system isn't recognised.
static void drawInfo(const ScreenState &s) {
  const UsbProbe p = usbProbe();
  const Rgb white{226, 232, 240};
  char line[40];
  fonts.setFont(u8g2_font_6x13_tf);
  text(2, 14, white, s.computer);
  snprintf(line, sizeof(line), "C%u %u %u", p.config.first[0], p.config.first[1], p.config.first[2]);
  text(2, 32, white, line);
  snprintf(line, sizeof(line), "D%u %u %u", p.device.first[0], p.device.first[1], p.device.first[2]);
  text(2, 50, white, line);
  snprintf(line, sizeof(line), "T%u %u %u %u %u", p.text.first[0], p.text.first[1], p.text.first[2], p.text.first[3],
           p.text.first[4]);
  text(2, 68, white, line);
}

static void drawMain(const ScreenState &s) {
  const Texts &t = kTexts[s.language];
  const Rgb color = colorsFor(s.view).text, grey{148, 163, 184}, amber{245, 158, 11};
  const bool russian = s.language == 2;
  const uint8_t *small = russian ? u8g2_font_6x13_t_cyrillic : u8g2_font_6x13_tf;
  const uint8_t *large = russian ? u8g2_font_10x20_t_cyrillic : u8g2_font_helvB14_tf;

  fonts.setFont(small);
  text(2, 12, grey, s.computer);
  if (s.caps) text(88, 12, amber, t.caps);
  textRight(158, 12, grey, "BLE");

  char line[32];
  const char *main = t.ready, *sub = t.readySub;
  switch (s.view) {
    case View::NoPhone: sub = t.noPhoneSub; break;
    case View::Pin: sub = t.pinSub; break;
    case View::Connected: main = t.linked; sub = t.linkedSub; break;
    case View::Typing:
      snprintf(line, sizeof(line), "%s %u%%", t.typing, s.percent);
      main = line;
      sub = "";
      break;
    case View::Done: main = t.done; sub = t.wiped; break;
    case View::Stopped: main = t.stopped; sub = t.wiped; break;
    case View::Error:
      snprintf(line, sizeof(line), "ERR %02u", static_cast<unsigned>(s.error));
      main = line;
      sub = t.errors[static_cast<uint8_t>(s.error) < 9 ? static_cast<uint8_t>(s.error) : 1];
      break;
    case View::Holding: main = t.hold; sub = t.holdSub; break;
    default: break;
  }

  if (s.view == View::Pin) {
    char half[4];
    fonts.setFont(u8g2_font_logisoso28_tn);
    snprintf(half, sizeof(half), "%03u", static_cast<unsigned>(s.pin / 1000 % 1000));
    text(18, 52, color, half);
    snprintf(half, sizeof(half), "%03u", static_cast<unsigned>(s.pin % 1000));
    text(88, 52, color, half);
  } else {
    fonts.setFont(large);
    if (fonts.getUTF8Width(main) > 156) fonts.setFont(russian ? u8g2_font_9x15_t_cyrillic : u8g2_font_helvB12_tf);
    text(2, 42, color, main);
  }
  fonts.setFont(small);
  if (s.view == View::Typing) {
    char speed[24];
    snprintf(speed, sizeof(speed), "HID @ %u ms", s.keyDelay);
    text(2, 74, grey, speed);
  } else {
    text(2, 74, grey, sub);
  }
  if (s.view == View::Typing || s.view == View::Holding) {
    canvas.fillRoundRect(2, 51, 156, 6, 3, rgb565({20, 26, 36}));
    canvas.fillRoundRect(2, 51, 4 + 152 * s.percent / 100, 6, 3, rgb565(color));
  }
}

void screenShow(const ScreenState &state) {
  static ScreenState shown;
  static bool first = true;
  if (!first && shown == state && state.view != View::Info) return;
  if (state.view == View::Info && shown == state && !first) return;
  first = false;
  shown = state;
  canvas.fillScreen(0);
  state.view == View::Info ? drawInfo(state) : drawMain(state);
  tft.drawRGBBitmap(0, 0, canvas.getBuffer(), 160, 80);
}

void screenLight(View view, bool off) {
  static uint32_t last = 0;
  if (millis() - last < 30) return;
  last = millis();
  float level = 1;
  if (view == View::Waiting || view == View::NoPhone || view == View::Info) {
    const float phase = (millis() % 3000) / 3000.0f;  // slow fade while waiting
    level = 0.12f + 0.88f * (0.5f + 0.5f * cosf(phase * 2 * PI));
  }
  setLed(colorsFor(view).light, off ? 0 : level);
}
