# SL 一键更新资料库间距 · 私人候选

这里不是整包更新。只更新 SL 已内置的“标准 / 宽松”资料库间距，不更新代码、云海、权限、桌面、学习记录或题库。主页 → 右上「空间设置」→「体验更新」。第一次用现有签装方式安装含此入口的新 IPA，再在 GitHub 官方页面确认一次只读授权。之后点击一次「更新资料库间距」就是对这一项的应用确认：校验成功才应用，失败保留当前状态，支持退回。无需网盘、购服务、TestFlight、后台轮询或把密码、令牌、证书交给助手。同一线上内容再次检查显示「已是最新版」。

## 本候选默认不联网

本仓库和构建配置未填真实 Client ID / 密钥 / 签名公钥 / 发布源。缺配置的 UI 只显示「未配置」，继续使用已验证 v2 的本地文件导入与原沙盒记录，连授权请求也不会发出。所有本轮外观和动作均为离线构建/测试候选，未签装、没部署也没真实 GitHub App。Debug 测试只用公开 RFC 8032 测试钥，App 的信任配置拒绝该测试公钥。

## 需本人完成的最短官方设置（未来、未授权执行）

1. 在本人 GitHub 创一个仅由自己安装的 [GitHub App](https://docs.github.com/en/apps/creating-github-apps/registering-a-github-app/registering-a-github-app)，开启 Device Flow，仓库权限只给 Contents: Read，安装范围只选择私有的 SL。保留仓库为私有。不授权写文件或 Actions。
2. 独立审核后可向新 IPA 提供非秘密配置：GitHub Client ID、SL numeric Repo ID、本人 numeric User ID、Ed25519 公钥、最低可接收线上修订号。不需要 GitHub App client secret 或长期令牌放进项目或 IPA；发包私钥只留发布者掌管，不交给 App。固定文件期望为现有私有 SL 仓库 main 下 ExperienceUpdates/latest.slx，本轮未创建该线上文件。
3. 先准备一个由发布者签名、手机重新验证的限幅体验包，验证真实授权 API 后，再用现成方式签装新 IPA。手机的“连接 GitHub”显示临时设备代码，只到 GitHub 官方域名操作，不给第三方。已批准的 Device Flow 令牌可以在不嵌入 client secret 的情况下刷新；手机钥匙串仅存本机且解锁时可用，不同步到 iCloud。长期过期、本人撤销或更换身份时仍需重连。「断开此设备」先在 App 沙盒原子记录停止恢复，再删本地钥匙串令牌。若删除失败可重试，重启不恢复旧令牌；若本机标记和钥匙串同时坏而无法确认，当前会话仍停用，会提示重试或去 GitHub 本人设置撤销。设备断开不代表服务端撤销。

## 风险和行为边界

- 只从 API 读取固定私人仓库的固定文件，不跟随跳转、不打开响应给出的其他 URL、限长，校验当前会话的本人 ID 和目标私人仓库 ID。失败、越权、断网、退出页面或取消都不应用；在 iOS 杀进程/网络中断时若令牌恰好轮换失败，需重新授权，不借用其他账号重试。
- 签名包格式复用原型：6 字节域首 53 4c 58 55 01 00 + 64 字节 Ed25519 签名 + 最多 4 KiB v2 五字段原数据。验签后才走现有严格字段/版本校验。已接受的新内容不会被离线随意抬高的版本号挡住，两套水位分开。回退后仍记住最高线上修订；历史包、同号不同内容都拒绝。缓存损坏不会自动覆写丢失水位；如果使用统一账本，暂停必失败的文件导入、应用和回退，保留原记录，注明来源。未配置在线源时不改变 v2 离线策略。
- 配置后新增独立事务文件 ExperienceContentState.json，只改变资料库间距；旧版 ExperienceUpdateState.json 仅作第一次迁移的只读来源。其他应用状态不写。撤销连接不删除已经应用的现有间距。
- 内容切面仍需 [Apple 2.5.2](https://developer.apple.com/app-store/review/guidelines/#software-requirements) 内部白名单：不下发脚本/HTML/WASM、原生代码、新系统能力、云媒体或任意第三方链接。

资料：[设备授权](https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/generating-a-user-access-token-for-a-github-app#using-the-device-flow-to-generate-a-user-access-token)、[设备授权的无 secret 刷新](https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/refreshing-user-access-tokens#refreshing-a-user-access-token-with-a-refresh-token)、[私有仓库 Contents](https://docs.github.com/en/rest/repos/contents#get-repository-content)。

## 可验收项

在候选根运行 node --test tools/test_content_hot_update.mjs：公认签名向量、坏签/超限/无效字段、分开水位/回退、源码选项。它是可执行的 Node 独立参照和源码路由检查，不是 Swift 实测。

Apple 工具链复验方法（完全本地假源：另测错误身份、错误仓库/不再私有、真实跨 await 的迟到答复、清除失败重启与重试）：

```sh
scratch="$(mktemp -d)"
SL_HOT_TEST_FIXTURE_DIR="$scratch" node --test tools/test_content_hot_update.mjs
swiftc App/ExperienceUpdates.swift App/ExperienceContent.swift App/ExperienceContentGitHub.swift App/ExperienceContentSession.swift tools/test_content_hot_update.swift -o "$scratch/content-probe"
"$scratch/content-probe" "$scratch"
```

然后用 Apple 模拟器核真实设置入口、未配置默认行为、本地导入与回退、资料库间距；授权接入需后续单独获批，用受限配置在本人 iPhone 验证；此工作树不发布也不签装。Windows 无 Swift/Xcode，所以不能把可运行 Node 参照说成 Swift、iPhone 或真实联网通过。

### r3 模拟器专项配方（尚未提交、未执行）

隔离候选的 .github/workflows/iphone.yml 是原同名 workflow 的**私有临时测试替代稿**，不能合进 main。只匹配私有 li2nengnai/SL、人工 dispatch、指定 ci/sl-content-r3-private-20261218。未来须经本轮用户单独许可，将这份受审候选提交到该隔离分支并以锁定的 16 文件 product 指纹触发；工作流入口本来就已在默认分支。随后只执行 tools/verify_content_hot_update_apple.sh：Foundation 真 Swift 假源事务 + 原 v2 离线回归 + 现有 SL scheme 的 SLUITests/SLContentHotUpdateUITests。只创建本次的 iPhone 15 Pro 模拟器、Debug Build 4。不会构建 IPA、上传 artifacts、签装、合并或发布，不会接触真实 GitHub 凭据或网络源。模拟器的 RFC 测试公钥/测试授权/临时损坏文件不进正式配置或 Release 分支。

原生场景：未配置不发送请求；模拟已授权用户点一次立即切到线上宽松，再点显示已是最新版；线上宽松后损坏测试账本并冷启，正确显示实际是本地标准且不覆盖原记录，同时关闭导入/回退；没有本地的另一个冷启测试显示内置标准。Swift 探针额外逐字节复查损坏的账本未被写回。语音读屏、真实钥匙串、真实 GitHub 授权、实体 iPhone 均不在模拟器成功覆盖范围内。

费用安全门：只准用单个标准 macos-15、18 分钟超时，不存 artifacts。GitHub [标准 macOS Runner 超出额度时的官方费率](https://docs.github.com/en/billing/reference/actions-runner-pricing)为每分钟 $0.062，按 18 分钟约 $1.12；参考 [私有仓库随计划包含的额度](https://docs.github.com/en/billing/reference/product-usage-included)。当前账户剩余额度/零超支设置未验证，不能承诺免费的运行。不在拿到本轮授权且确认有覆盖本次的额度/不超支保护前触发。
