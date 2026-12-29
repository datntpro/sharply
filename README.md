# Sharply

A free macOS menu bar app that makes text look smoother on external monitors by using HiDPI scaling.

[Tiếng Việt](#tiếng-việt) · [English](#english)

**Status:** first usable version, still young. Sharply is an independent project with its own code and design. It relies on private macOS display APIs, so a macOS update may break it.

---

## Tiếng Việt

### Tính năng

- **HiDPI cho màn ngoài.** Kéo thanh để chọn cỡ, chọn tần số quét, bấm bật. Cỡ mới tự trả lại sau 15 giây nếu bạn không bấm **Giữ**.
- **Cỡ yêu thích.** Bấm ngôi sao để lưu, bấm vào cỡ đã lưu để đổi, bấm chuột phải để xoá.
- **Phím tắt ở mọi nơi**, đổi được trong Cài đặt: `⌃⌥⌘H` bật hoặc tắt HiDPI, `⌃⌥⌘]` và `⌃⌥⌘[` đổi qua các cỡ yêu thích. Trong lúc Sharply đang đổi màn, chờ bạn bấm Giữ hoặc đang trả màn về như cũ, phím tắt đổi cỡ chưa có tác dụng và app sẽ báo ngắn.
- **Nhớ theo từng màn hình.** Cấu hình bạn đã bấm Giữ tự bật lại sau khi mở app, ngủ dậy hoặc cắm lại màn. Có thể tắt trong Cài đặt. Nếu bạn tắt nhân bản màn hình trong Cài đặt hệ thống, Sharply coi là bạn muốn tắt và không tự bật lại.
- **Độ sáng, âm lượng, cổng vào** của màn hình, chỉ hiện nếu màn hỗ trợ (DDC/CI).
  Trong Cài đặt có thể đặt phím tắt tăng giảm độ sáng và âm lượng (mặc định chưa đặt).
- **Làm tối thêm** bằng phần mềm, luôn chừa lại ít nhất 20% độ sáng. Tự hết khi thoát app, và trở lại khi mở app.
- Tiếng Việt và tiếng Anh theo ngôn ngữ máy, giao diện sáng và tối, tuỳ chọn mở khi đăng nhập (mặc định tắt).

### Cài đặt

Cần macOS 14 trở lên và máy Mac chip Apple.

**Tải sẵn:** lấy file zip ở [trang phát hành](https://github.com/datntpro/sharply/releases), giải nén, kéo `Sharply.app` vào thư mục Ứng dụng rồi mở. App chưa được Apple xác nhận nên macOS sẽ chặn lần mở đầu; cho phép tại Cài đặt hệ thống › Quyền riêng tư & Bảo mật.

**Tự build** (cần Xcode):

```sh
git clone https://github.com/datntpro/sharply.git
cd sharply
./scripts/build-app.sh          # tạo build/Sharply.app
```

Khi tự build, kéo `build/Sharply.app` vào thư mục Ứng dụng rồi mở. Hãy thoát app chỉnh màn hình khác như BetterDisplay trước, vì hai app sẽ tranh nhau điều khiển màn; Sharply không cho bật HiDPI khi thấy app đó đang chạy, và cảnh báo nếu app đó mở sau khi HiDPI đã bật.

`./scripts/build-app.sh --zip` tạo thêm file zip để chép sang máy khác.

### Khi màn hình bị lỗi

Thử lần lượt:

1. **Chờ 15 giây.** Cấu hình mới chưa bấm Giữ sẽ tự trả lại.
2. **Bấm `⌃⌥⌘H`** để tắt HiDPI.
3. **Thoát Sharply** hoặc rút cáp màn ngoài. Theo thiết kế, thay đổi HiDPI và làm tối chỉ tồn tại khi app chạy, nên mất cả khi app bị buộc thoát. Đã kiểm trên một máy M1 Pro chạy macOS 27.3, chưa kiểm trên máy và bản macOS khác.
4. **Giữ phím `⌥` Option khi mở app**, giữ tới khi thấy thông báo đã bỏ qua. Lần đó Sharply không tự bật HiDPI. Có thể dùng lệnh `open -a Sharply --args --safe`.
5. **Xoá hết cài đặt:** thoát app rồi chạy `defaults delete io.github.datntpro.sharply`.

Nếu tự bật lại thất bại 2 lần liền, Sharply trả màn về như cũ, báo lỗi và dừng. Nếu app bị đóng đột ngột trong lúc HiDPI đang bật, kể cả do buộc thoát hay mất điện, lần mở sau sẽ báo và không tự bật.

Nếu mất hình sau khi đổi cổng vào, hãy dùng nút trên màn hình để đổi lại. Độ sáng, âm lượng và cổng vào do màn hình tự lưu, nên không trở về khi thoát Sharply.

### Gập nắp, thêm hoặc bớt màn hình

HiDPI được viết để chạy tiếp khi bạn gập hay mở nắp máy. Nếu macOS bỏ nhân bản vì số màn thay đổi, Sharply tự bật lại sau vài giây. Khi tắt HiDPI mà số màn đã khác lúc bật, Sharply giữ cách xếp màn hiện tại của macOS chứ không xếp lại như cũ. Gập và mở nắp đã được thử trên một máy M1 Pro với một màn ngoài.

### Giới hạn

- Mỗi lúc chỉ một màn ngoài dùng được HiDPI. Màn tích hợp không bao giờ bị thay đổi cỡ.
- Hai màn giống hệt nhau có thể bị macOS cấp cùng một mã nhận dạng, khi đó Sharply không phân biệt được cài đặt của chúng.
- Cỡ và tần số cao nhất tuỳ vào chip và cổng nối. App bắt đầu ở khoảng 80% cỡ gốc và tối đa 60 Hz, bạn tự tăng khi thấy ổn. Nếu macOS từ chối, hãy chọn cỡ nhỏ hơn hoặc tần số thấp hơn.
- Chọn 60 Hz thì macOS có thể vẫn quét màn ở tần số cao hơn; menu ghi cả hai con số.
- Khi bật HiDPI, Sharply dùng dải màu ghi trong hồ sơ màu của màn; nếu không đọc được thì dùng sRGB và màu có thể hơi khác. HDR chưa được hỗ trợ.
- Khi đổi cỡ, màn chớp và cửa sổ có thể xê dịch.
- Làm tối thêm không làm tối con trỏ chuột.
- Một số bộ chia hoặc cáp chuyển không truyền lệnh DDC/CI. Một số màn cần bật DDC/CI trong menu riêng.

---

## English

### Features

- **HiDPI for external monitors.** Drag the slider to a size, pick a refresh rate, turn it on. A new size undoes itself after 15 seconds unless you press **Keep**.
- **Favorite sizes.** Press the star to save, click a saved size to switch, right-click to remove.
- **Global shortcuts**, changeable in Settings: `⌃⌥⌘H` turns HiDPI on or off, `⌃⌥⌘]` and `⌃⌥⌘[` move through favorites. While Sharply is changing the display, waiting for Keep or putting the display back, switching sizes has no effect and the app briefly says so.
- **Remembers each display.** Setups you kept come back after launch, sleep or reconnecting. You can turn this off in Settings. If you turn mirroring off in System Settings, Sharply takes that as your choice and leaves HiDPI off.
- **Monitor brightness, volume and input**, shown only if the monitor supports them (DDC/CI).
  Settings has optional shortcuts for brightness and volume, not set at first.
- **Extra dimming** in software. At least 20% of the light always stays. It ends when the app quits and returns when it opens.
- Vietnamese and English following the system language, light and dark appearance, optional open at login (off by default).

### Install

Needs macOS 14 or later and a Mac with Apple silicon.

**Download:** get the zip from the [releases page](https://github.com/datntpro/sharply/releases), unpack it, drag `Sharply.app` to Applications and open it. Apple has not notarized the app, so macOS blocks the first launch; allow it in System Settings › Privacy & Security.

**Build it yourself** (needs Xcode):

```sh
git clone https://github.com/datntpro/sharply.git
cd sharply
./scripts/build-app.sh          # makes build/Sharply.app
```

If you built it, drag `build/Sharply.app` to Applications and open it. Quit other display tools such as BetterDisplay first, because both would try to control the display; Sharply will not turn HiDPI on while it sees one running, and warns you if one starts later.

`./scripts/build-app.sh --zip` also makes a zip to copy to another Mac.

### If the picture goes wrong

Try these in order:

1. **Wait 15 seconds.** A new setup that was not kept undoes itself.
2. **Press `⌃⌥⌘H`** to turn HiDPI off.
3. **Quit Sharply** or unplug the monitor. By design, HiDPI and dimming last only while the app runs, so they also end if it is forced to quit. Checked on one M1 Pro with macOS 27.3, not on other Macs or macOS versions.
4. **Hold `⌥` Option while opening the app**, until it says it skipped. Sharply then does not turn HiDPI on by itself. `open -a Sharply --args --safe` does the same.
5. **Erase all settings:** quit the app and run `defaults delete io.github.datntpro.sharply`.

If turning HiDPI back on fails twice in a row, Sharply restores the display, reports it and stops. If the app ends unexpectedly while HiDPI is on, including a forced quit or power loss, the next launch says so and leaves HiDPI off.

If the picture is gone after switching inputs, use the monitor's own buttons to switch back. The monitor itself stores brightness, volume and input, so quitting Sharply does not undo them.

### Closing the lid, adding or removing displays

HiDPI is meant to keep running when you close or open the lid. If macOS drops the mirror because the set of displays changed, Sharply turns it back on after a few seconds. If the set is different when you turn HiDPI off, Sharply keeps macOS's current arrangement instead of forcing the old one. Closing and opening the lid was tried on one M1 Pro with one external monitor.

### Limits

- Only one external display can use HiDPI at a time. The built-in display's size is never changed.
- macOS may give two identical monitors the same identifier. Sharply then cannot tell their settings apart.
- The highest size and rate depend on the chip and the connection. Sharply starts at about 80% of the native size and at most 60 Hz; raise it once that works. If macOS refuses, pick a smaller size or a lower rate.
- At 60 Hz, macOS may still refresh the monitor at a higher rate; the menu shows both numbers.
- With HiDPI on, Sharply uses the color range in the monitor's color profile. If it cannot be read, sRGB is used and colors may look slightly different. HDR is not supported yet.
- The display flickers and windows may move when the size changes.
- Extra dimming does not darken the mouse pointer.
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
