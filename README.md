# isaacsim-starter

Isaac Sim 单用（不装 Isaac Lab）的环境模板。本机需要的适配都在这个目录里，不改全局
uv / git 配置；新项目从这里拷配置和脚本，代码写在项目自己那边。

## 安装

```bash
./scripts/sync.sh      # 172 个包，.venv 约 23 GB
./run --sync           # 同上
```

先加载 `scripts/env.sh`（超时和镜像设置是装得下来的必要条件），再跑 `uv sync`。
**不要绕开它们直接 `uv sync`**。装坏了、或者怀疑环境不对，跑 `./scripts/check.sh`。

## 运行

```bash
./run python scripts/app.py --headless --steps 30   # 空 stage 跑 30 帧退出
./run --empty                                       # Isaac Sim 编辑器，空场景
./run --help
```

`scripts/app.py` 是写工具的起点：`SimulationApp` 起来之后才能 import Kit 和 USD 的模块，
顺序写错了会炸，所以它把这段固定成模板。

git 依赖默认走镜像，`GIT_MIRROR= ./run ...` 关掉。
