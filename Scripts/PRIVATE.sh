#!/bin/bash
# 亚瑟定制私有脚本
# 落点：H:\OpenWRT-CI-main\Scripts\PRIVATE.sh
# 机制：Scripts/Packages.sh 第 138-140 行会 source 本文件
# 注意：执行时工作目录是克隆下来的 OpenWrt 源码根目录，不是本 CI 仓库根目录
# 依赖：UPDATE_PACKAGE 函数由 Packages.sh 定义，本文件在其末尾被 source，可直接使用

# ===== 家长控制 =====
# sirpdboy/luci-app-parentcontrol 根目录自带 Makefile，可直接当包用
UPDATE_PACKAGE "parentcontrol" "sirpdboy/luci-app-parentcontrol" "main"

# ===== 访问 AP/光猫 =====
# kenzok8/small-package 是大杂烩，用 pkg 参数从仓库里单独提取 luci-app-ap-modem
UPDATE_PACKAGE "luci-app-ap-modem" "kenzok8/small-package" "main" "pkg"

# ===== Lucky 大吉 =====
# gdy666/luci-app-lucky，默认分支 main，仓库自带 Makefile
UPDATE_PACKAGE "lucky" "gdy666/luci-app-lucky" "main"

# ===== OAF 行为管理 =====
# destan19/OpenAppFilter，master 分支
# 第 5 个参数把 feeds 里旧的 open-app-filter / luci-app-appfilter / oaf 目录一并删除，
# 避免和原版组件冲突（这是 Packages.sh 第 46 行注释给出的官方写法）
UPDATE_PACKAGE "open-app-filter" "destan19/OpenAppFilter" "master" "" "luci-app-appfilter oaf"

# ===== Turbo ACC 网络加速 =====
# mufeng05/turboacc 根目录没有 Makefile，不能直接当包用。
# 正确做法：克隆到源码根目录，执行它自带的 add_turboacc.sh，
# 该脚本会按内核版本选择补丁并生成 ./package/turboacc/luci-app-turboacc 等目录。
if grep -q '^CONFIG_PACKAGE_luci-app-turboacc=y' "$GITHUB_WORKSPACE/Config/PRIVATE.txt" 2>/dev/null; then
    rm -rf ./turboacc
    git clone --depth=1 --single-branch --branch main https://github.com/mufeng05/turboacc.git ./turboacc
    bash ./turboacc/add_turboacc.sh
    rm -rf ./turboacc
    # 修复：ImmortalWrt 源码自带 hack-*/952-net-conntrack-events-support-multiple-registrant.patch，
    # add_turboacc.sh 又会复制一份 952-add-...patch 到同目录。两个补丁同编号会被依次应用，
    # 后一个因改动已打上而失败，导致 toolchain/kernel-headers 编译中止（退出码 2）。
    # 删除源码自带的那份，保留 Turbo ACC 的版本（实测能完整应用，且 953-shortcut-fe 补丁依赖它）。
    rm -f ./target/linux/generic/hack-*/952-net-conntrack-events-support-multiple-registrant.patch
fi

# ===== OpenVPN 服务器：改用 openwrt.ai 私有包（kiddin9/op-packages，6.0-r3） =====
# 现网 Kwrt 装的是 luci-app-openvpn-server-client 6.0-r1，源码开源在 kiddin9/op-packages。
# 官方 luci-app-openvpn-server 与私有包的 LuCI 控制器同名
# （luci.controller.openvpn-server，菜单 admin/vpn/openvpn-server），同时编译会互相覆盖，
# 所以删除官方包，只保留私有包。
if grep -q '^CONFIG_PACKAGE_luci-app-openvpn-server-client=y' "$GITHUB_WORKSPACE/Config/PRIVATE.txt" 2>/dev/null; then
    rm -rf ./feeds/luci/applications/luci-app-openvpn-server
    # 第4个参数 pkg：从大杂烩仓库里只提取 luci-app-openvpn-server-client 到 package/，
    # 其余目录自动丢弃，不会污染配置（这是 UPDATE_PACKAGE 的官方用法）
    UPDATE_PACKAGE "luci-app-openvpn-server-client" "kiddin9/op-packages" "main" "pkg"
fi
# openvpn-openssl、openvpn-easy-rsa、kmod-tun 由 feeds 原生提供，无需额外拉取。

# ===== 组播转换 =====
# luci-app-msd_lite 与 msd_lite 主程序均在 immortalwrt feed 默认分支，无需第三方源。
