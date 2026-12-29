# Sharply

A free macOS menu bar app that makes text look smoother on external monitors by using HiDPI scaling.

**Status:** early prototype, not ready for daily use yet.

Sharply is an independent project with its own code and design. It relies on private macOS display APIs, so a macOS update may break it.

---

Sharply là app miễn phí trên thanh menu của macOS, giúp chữ mượt hơn trên màn hình ngoài nhờ HiDPI. App đang ở bản thử, chưa nên dùng hằng ngày.

## Build and try / Build và thử

Needs macOS 14 or later and Xcode. No other tools or libraries.

```sh
swift test                 # logic tests, use a simulated display
./scripts/build-app.sh     # makes build/Sharply.app, signed ad-hoc
build/Sharply.app/Contents/MacOS/Sharply --info   # read-only display report
```

Sharply creates a virtual HiDPI display and has the external monitor mirror it. Every trial undoes itself after 15 seconds unless you press **Giữ** (Keep). Changes last only while the app runs: nothing is written to system files, and no admin rights are needed. Quit other display tools such as BetterDisplay first.

Sharply tạo một màn ảo HiDPI rồi cho màn ngoài nhân bản nó. Mỗi lần thử tự trả lại sau 15 giây nếu bạn không bấm **Giữ**. Thay đổi chỉ tồn tại khi app đang chạy: không ghi file hệ thống, không cần quyền quản trị. Hãy thoát các app chỉnh màn hình khác như BetterDisplay trước khi thử.

## License

MIT
