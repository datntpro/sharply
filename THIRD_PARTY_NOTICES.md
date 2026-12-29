# Third-party notices

Sharply contains no third-party source code or libraries. It is built only with Apple's system frameworks.

The way it reaches a monitor on Apple silicon (`Sources/Sharply/AppleSiliconDDC.swift`) was written for this project, but relies on knowledge that these open source projects made public. No code was copied from them.

- [MonitorControl](https://github.com/MonitorControl/MonitorControl), MIT License
- [m1ddc](https://github.com/waydabber/m1ddc), MIT License

The monitor commands follow the public VESA DDC/CI and MCCS standards.
