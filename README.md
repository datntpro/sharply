# Sharply

A free macOS menu bar app that makes text look smoother on external monitors by using HiDPI scaling.

[Tiếng Việt](#tiếng-việt) · [English](#english)

**Status:** first usable version, still young. Sharply is an independent project with its own code and design. It relies on private macOS display APIs, so a macOS update may break it.

---

## Tiếng Việt

### Tính năng

- **HiDPI cho màn ngoài.** Kéo thanh để chọn cỡ, chọn tần số quét, bấm bật. Cỡ mới tự trả lại sau 15 giây nếu bạn không bấm **Giữ**.
- **Cỡ yêu thích.** Bấm ngôi sao để lưu, bấm vào cỡ đã lưu để đổi, bấm chuột phải để xoá.
- **Phím tắt ở mọi nơi**, đổi được trong Cài đặt: `⌃⌥⌘H` bật hoặc tắt HiDPI, `⌃⌥⌘]` và `⌃⌥⌘[` đổi qua các cỡ yêu thích.
- **Nhớ theo từng màn hình.** Cấu hình bạn đã bấm Giữ tự bật lại sau khi mở app, ngủ dậy hoặc cắm lại màn. Có thể tắt trong Cài đặt.
- **Độ sáng, âm lượng, cổng vào** của màn hình, chỉ hiện nếu màn hỗ trợ (DDC/CI).
- **Làm tối thêm** bằng phần mềm, luôn chừa lại ít nhất 20% độ sáng và tự hết khi thoát app.
- Tiếng Việt và tiếng Anh theo ngôn ngữ máy, giao diện sáng và tối, tuỳ chọn mở khi đăng nhập (mặc định tắt).

### Cài đặt

Cần macOS 14 trở lên, máy Mac chip Apple và Xcode. Chưa có bản tải sẵn.

```sh
git clone https://github.com/datntpro/sharply.git
cd sharply
./scripts/build-app.sh          # tạo build/Sharply.app
```

Kéo `build/Sharply.app` vào thư mục Ứng dụng rồi mở. Hãy thoát app chỉnh màn hình khác như BetterDisplay trước, vì hai app sẽ tranh nhau điều khiển màn; Sharply không cho bật HiDPI khi thấy app đó đang chạy.

`./scripts/build-app.sh --zip` tạo thêm file zip để chép sang máy khác. App chỉ ký tạm, nên máy khác sẽ chặn lần mở đầu. Cho phép tại Cài đặt hệ thống › Quyền riêng tư & Bảo mật.

### Khi màn hình bị lỗi

Thử lần lượt:

1. **Chờ 15 giây.** Cấu hình mới chưa bấm Giữ sẽ tự trả lại.
2. **Bấm `⌃⌥⌘H`** để tắt HiDPI.
3. **Thoát Sharply** hoặc rút cáp màn ngoài. Mọi thay đổi HiDPI và làm tối đều mất khi app dừng, kể cả khi bị buộc thoát.
4. **Giữ phím `⌥` Option khi mở app**, giữ tới khi thấy thông báo đã bỏ qua. Lần đó Sharply không tự bật HiDPI. Có thể dùng lệnh `open -a Sharply --args --safe`.
5. **Xoá hết cài đặt:** thoát app rồi chạy `defaults delete io.github.datntpro.sharply`.

Nếu tự bật lại thất bại 2 lần liền, Sharply trả màn về như cũ, báo lỗi và dừng. Nếu app bị đóng đột ngột trong lúc đó, lần mở sau sẽ không tự bật.

Nếu mất hình sau khi đổi cổng vào, hãy dùng nút trên màn hình để đổi lại. Độ sáng, âm lượng và cổng vào do màn hình tự lưu, nên không trở về khi thoát Sharply.

### Giới hạn

- Mỗi lúc chỉ một màn ngoài dùng được HiDPI. Màn tích hợp không bao giờ bị thay đổi cỡ.
- Cỡ và tần số cao nhất tuỳ vào chip và cổng nối. Nếu macOS từ chối, hãy chọn cỡ nhỏ hơn hoặc tần số thấp hơn.
- Khi bật HiDPI, màu có thể hơi khác vì màn ảo khai báo sRGB. HDR chưa được hỗ trợ.
- Khi đổi cỡ, màn chớp và cửa sổ có thể xê dịch.
- Làm tối thêm không làm tối con trỏ chuột, và không được nhớ sau khi thoát app.
- Một số bộ chia hoặc cáp chuyển không truyền lệnh DDC/CI. Một số màn cần bật DDC/CI trong menu riêng.

---

## English

### Features

- **HiDPI for external monitors.** Drag the slider to a size, pick a refresh rate, turn it on. A new size undoes itself after 15 seconds unless you press **Keep**.
- **Favorite sizes.** Press the star to save, click a saved size to switch, right-click to remove.
- **Global shortcuts**, changeable in Settings: `⌃⌥⌘H` turns HiDPI on or off, `⌃⌥⌘]` and `⌃⌥⌘[` move through favorites.
- **Remembers each display.** Setups you kept come back after launch, sleep or reconnecting. You can turn this off in Settings.
- **Monitor brightness, volume and input**, shown only if the monitor supports them (DDC/CI).
- **Extra dimming** in software. At least 20% of the light always stays, and it ends when the app quits.
- Vietnamese and English following the system language, light and dark appearance, optional open at login (off by default).

### Install

Needs macOS 14 or later, a Mac with Apple silicon, and Xcode. There is no ready-made download yet.

```sh
git clone https://github.com/datntpro/sharply.git
cd sharply
./scripts/build-app.sh          # makes build/Sharply.app
```

Drag `build/Sharply.app` to Applications and open it. Quit other display tools such as BetterDisplay first, because both would try to control the display; Sharply will not turn HiDPI on while it sees one running.

`./scripts/build-app.sh --zip` also makes a zip to copy to another Mac. The app is only signed ad hoc, so another Mac blocks the first launch. Allow it in System Settings › Privacy & Security.

### If the picture goes wrong

Try these in order:

1. **Wait 15 seconds.** A new setup that was not kept undoes itself.
2. **Press `⌃⌥⌘H`** to turn HiDPI off.
3. **Quit Sharply** or unplug the monitor. All HiDPI and dimming changes end with the app, even if it is forced to quit.
4. **Hold `⌥` Option while opening the app**, until it says it skipped. Sharply then does not turn HiDPI on by itself. `open -a Sharply --args --safe` does the same.
5. **Erase all settings:** quit the app and run `defaults delete io.github.datntpro.sharply`.

If turning HiDPI back on fails twice in a row, Sharply restores the display, reports it and stops. If the app ends unexpectedly while doing so, the next launch does not try again.

If the picture is gone after switching inputs, use the monitor's own buttons to switch back. The monitor itself stores brightness, volume and input, so quitting Sharply does not undo them.

### Limits

- Only one external display can use HiDPI at a time. The built-in display's size is never changed.
- The highest size and rate depend on the chip and the connection. If macOS refuses, pick a smaller size or a lower rate.
- Colors may look slightly different with HiDPI on, because the virtual display is described as sRGB. HDR is not supported yet.
- The display flickers and windows may move when the size changes.
- Extra dimming does not darken the mouse pointer and is not remembered after quitting.
- Some hubs and adapters do not pass DDC/CI commands. Some monitors need DDC/CI turned on in their own menu.

---

## How it works

Sharply creates a virtual HiDPI display and has the external monitor mirror it while staying at its native resolution. Changes are made for the app's lifetime only. Nothing is written to system files and no admin rights are needed. Settings, including an identifier macOS gives each display, stay in this Mac's preferences; Sharply makes no network connections.

## Development

```sh
swift test                                        # uses simulated displays only
build/Sharply.app/Contents/MacOS/Sharply --info   # read-only display report
swift scripts/make-icon.swift                     # redraws the app icon
```

`SharplyCore` holds the logic and touches no display. `VirtualDisplayBridge` wraps the private virtual display classes. `Sharply` is the app.

## License

[MIT](LICENSE). See also [third-party notices](THIRD_PARTY_NOTICES.md).
