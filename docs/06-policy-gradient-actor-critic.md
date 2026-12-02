---
title: "6. 策略梯度与 Actor-Critic"
weight: 7
---

> **本章回答的问题**：能不能不估价值、直接对"策略参数"做梯度上升？梯度从哪来——环境未知为什么也能算？为什么"先走完再更新"方差不小、加一个基线又**不会**引入偏差？GAE 那个 $\gamma\lambda$ 到底在调什么？

> **证据强度**：📕 教科书结论 —— 策略梯度定理、基线的无偏性、GAE 的 telescoping 恒等式都有严格证明。本章的每个公式你都能手推一遍，**建议真的推**（尤其 6.3 与 6.7）。

> **本章边界**：本章写轨迹分布、策略梯度定理、REINFORCE、基线、Actor-Critic、GAE。**不写** PPO 的 clip 目标（→第 7 章）；**不写** token 级 MDP 与组内 baseline（→第 9、12 章）；**不写**优势归一化等工程细节（→第 7 章与实验 E1）。

---

### 6.1 为什么要绕开值函数

> **本节回答的问题**：第 5 章已经能估 $Q$ 了，为什么还需要另一条路？值函数路线在什么情况下会崩掉？

第 5 章的路子是"先估 $Q(s,a)$，再对 $a$ 取 $\arg\max$"。它在三种情况下会难受：

| 情况 | 为什么值函数路线难受 |
|---|---|
| **连续 / 大规模动作** | 要对 $a$ 做 $\arg\max$，没有解析解就得再套一层优化 |
| **需要随机策略** | $\arg\max$ 给出确定性策略；有些任务（对抗、多峰）必须随机 |
| **只关心策略好坏** | 估准 $Q$ 比"把策略调好"要求更高——中间的估值精度是白花的成本 |

策略梯度的思路是**换掉被优化的对象**：不再估 $Q$，而是把策略本身参数化，直接对"期望回报"求梯度。

$$
\pi_{\theta}\left(a\mid s\right)\ \text{可微},\qquad
J\left(\theta\right)=\mathbb E_{\tau\sim p_{\theta}}\left[R\left(\tau\right)\right]
$$

**逐项读**：① 策略由 $\theta$ 参数化（softmax、高斯、或 LLM 的自回归分布）；② $J$ 是"按当前策略跑出来的期望回报"；③ **目标直接是 $J$，不再有中间量 $Q$**——所有误差都集中在策略参数上。

**代价立刻出现**：$J(\theta)$ 是"对轨迹分布求期望"，而轨迹分布**依赖 $\theta$**。也就是说，改变 $\theta$ 不只改变动作，还改变"会遇到什么状态"。这个耦合正是下一节要形式化的东西。

**小结**：策略梯度把"先估值再取最大"换成"直接优化策略"，解决了连续动作与随机策略的需求，代价是期望分布随参数变化——这让求导比监督学习复杂。

---

### 6.2 轨迹分布：策略梯度的真正对象

> **本节回答的问题**：一条轨迹的概率怎么算？哪些因子依赖 $\theta$、哪些不依赖？

一条长度为 $T$ 的轨迹 $\tau=(s_0,a_0,r_1,s_1,\dots,s_T)$ 的概率可以逐因子拆开：

$$
p_{\theta}\left(\tau\right)=\rho_{0}\left(s_{0}\right)\prod_{t=0}^{T-1}\pi_{\theta}\left(a_{t}\mid s_{t}\right)P\left(s_{t+1}\mid s_{t},a_{t}\right)
$$

**逐项读**：① $\rho_0$ 是初始状态分布，**由环境决定，与 $\theta$ 无关**；② 中间是策略因子——**唯一依赖 $\theta$ 的部分**；③ 最后是环境转移 $P$——**也由环境决定，与 $\theta$ 无关**（即使我们不知道它）。

**这行式子是全章的枢轴**：它说明"$\theta$ 只通过**策略**影响轨迹"。于是求导时，环境的两个因子会以某种方式消失——这就是"无模型也能算梯度"的根本原因。

期望回报写成对轨迹分布求期望：

$$
J\left(\theta\right)=\sum_{\tau}p_{\theta}\left(\tau\right)R\left(\tau\right)
$$

**逐项读**：① 求和（或积分）遍历所有可能轨迹；② $R(\tau)$ 是这条轨迹的回报（可以是折扣和，也可以是最终奖励）；③ 注意这里**没有任何"对状态分布"的显式依赖**——状态分布是由 $p_\theta$ 隐式决定的。

**小结**：轨迹分布分解成"初始分布 × 策略 × 转移"，只有策略依赖 $\theta$。这个结构保证了下一节的梯度只与策略有关。

---

### 6.3 策略梯度定理：log-derivative 的一步

> **本节回答的问题**：对"期望的期望"求导，怎么算？为什么环境的未知性不构成障碍？

**第一步：把求导推进求和号，并用 log-derivative 技巧**（对 $p_\theta>0$）：

$$
\nabla_{\theta}p_{\theta}\left(\tau\right)=p_{\theta}\left(\tau\right)\nabla_{\theta}\log p_{\theta}\left(\tau\right)
$$

**逐项读**：① 恒等式来自 $\nabla\log f=\nabla f/f$；② 它把"对概率求导"变成"对**对数概率**求导再乘回概率"；③ 好处是乘回概率后，**又能写回期望的形式**——于是可以采样估计。

**第二步：对 log 轨迹概率求导，环境项消失**：

$$
\nabla_{\theta}\log p_{\theta}\left(\tau\right)
=\underbrace{\nabla_{\theta}\log\rho_{0}}_{\,=0\,}
+\sum_{t=0}^{T-1}\nabla_{\theta}\log\pi_{\theta}\left(a_{t}\mid s_{t}\right)
+\underbrace{\sum_{t=0}^{T-1}\nabla_{\theta}\log P\left(s_{t+1}\mid s_{t},a_{t}\right)}_{\,=0\,}
$$

**逐项读**：① 初始分布与 $\theta$ 无关 → 梯度为零；② 环境转移与 $\theta$ 无关 → 梯度为零；③ **只剩策略项**——所以即使 $P$ 完全未知，梯度也照样能算。这就是策略梯度相对值函数路线的**结构性优势**。

**第三步：代回得到策略梯度定理**（📕）：

$$
\boxed{\ \nabla_{\theta}J\left(\theta\right)=\mathbb E_{\tau\sim p_{\theta}}\left[\sum_{t=0}^{T-1}\nabla_{\theta}\log\pi_{\theta}\left(a_{t}\mid s_{t}\right)R\left(\tau\right)\right]\ }
$$

**逐项读**：① 期望对**当前策略采出的轨迹**取；② 每一项是"这个动作的对数概率梯度"乘上"整条轨迹的回报"；③ 直观含义：**做得好的轨迹，把它里面每个动作的概率都往上推**——只是"好"由 $R(\tau)$ 来度量。

**第四步：用因果性把它收紧**。$t$ 时刻的动作不可能影响 $t$ 之前的奖励，所以

$$
\mathbb E\left[\nabla_{\theta}\log\pi_{\theta}\left(a_{t}\mid s_{t}\right)r_{t'}\right]=0\quad\left(t'<t\right)
$$

**逐项读**：① 对 $a_t$ 求期望时，$\sum_a\nabla\pi_\theta(a\mid s_t)=0$（概率归一化的导数）；② 而 $r_{t'}$ 与 $a_t$ 无关，可以提到求和号外；③ 于是**过去的奖励被消掉**，$R(\tau)$ 可以换成"从 $t$ 开始的回报" $G_t$。

$$
\nabla_{\theta}J\left(\theta\right)=\mathbb E\left[\sum_{t=0}^{T-1}\nabla_{\theta}\log\pi_{\theta}\left(a_{t}\mid s_{t}\right)G_{t}\right]
$$

**逐项读**：① 这一形式叫**reward-to-go**，方差显著低于用整条 $R(\tau)$；② 它同时是"每个动作只为自己之后的后果负责"的数学表达——这就是信用分配的起点；③ 第 4 章的 $\delta_t$ 与它的关系在 6.6 会接上。

**小结**：策略梯度定理的推导只有三步：log-derivative 技巧、环境项因与 $\theta$ 无关而消失、因果性把回报截断成 $G_t$。**它不需要知道 $P$**，这是它相对第 5 章的根本优势。

---

### 6.4 REINFORCE：无偏，但方差很大

> **本节回答的问题**：把定理变成算法，最朴素的做法是什么？它的方差不小，为什么？

用采样估计期望，就得到 **REINFORCE**：

$$
\theta\leftarrow\theta+\alpha\,\frac{1}{N}\sum_{i=1}^{N}\sum_{t}\nabla_{\theta}\log\pi_{\theta}\left(a_{t}^{\left(i\right)}\mid s_{t}^{\left(i\right)}\right)G_{t}^{\left(i\right)}
$$

**逐项读**：① 跑 $N$ 条完整轨迹；② 每条轨迹上按"对数概率梯度 × 回报"累加；③ 用样本平均代替期望——**对 $\nabla J$ 是无偏的**（因为 $G_t$ 是真样本）。

**方差从哪来**（三个独立来源）：

| 来源 | 机制 | 后果 |
|---|---|---|
| **回报的随机性** | 同一条策略、同一个状态，$G_t$ 也可能差很多 | 方差随轨迹长度增长（与 4.3 节同源） |
| **梯度的方向** | $\nabla\log\pi$ 的模长与动作概率有关（概率小时很大） | 少数样本主导更新 |
| **信用分配的粗粒度** | $G_t$ 里包含与当前动作无关的后续随机性 | "噪声"被原样乘进去 |

**两个降方差的直接手段**：

- **reward-to-go**（已在 6.3 得到）：把 $R(\tau)$ 换成 $G_t$，去掉与 $a_t$ 无关的过去奖励；
- **基线**（下一节）：把 $G_t$ 换成 $G_t-b(s_t)$，中心化，**不改变期望**。

> ⚠️ **常见错误**：以为"多采样本就能解决方差"。采集只降 $\sqrt{N}$ 的统计误差，**不降单样本本身的方差**；后者要靠 baseline 与 critic。

**小结**：REINFORCE 是策略梯度定理的直译：无偏、简单、方差大。它的方差有三类来源，其中"信用分配粗"这一类正是 Actor-Critic 与 GAE 要治的。

---

### 6.5 基线：为什么减掉它不引入偏差

> **本节回答的问题**：为什么可以减掉一个 $b(s)$ 而不改变梯度的期望？最优的 $b$ 是什么？

**结论**（📕）：对任意只依赖状态的函数 $b(s)$，

$$
\mathbb E_{a\sim\pi_{\theta}\left(\cdot\mid s\right)}\left[\nabla_{\theta}\log\pi_{\theta}\left(a\mid s\right)b\left(s\right)\right]=0
$$

**逐项读**：① 左边是"对动作求期望"；② 若它恒为零，则减掉 $b(s)$ 不改变梯度均值；③ 下面一行给出为什么为零。

**证明只有一行**：把 $b(s)$ 提出来，并利用 $\nabla_{\theta}\sum_a\pi_\theta(a\mid s)=\nabla_\theta 1=0$：

$$
b\left(s\right)\sum_{a}\nabla_{\theta}\pi_{\theta}\left(a\mid s\right)
=b\left(s\right)\nabla_{\theta}\underbrace{\sum_{a}\pi_{\theta}\left(a\mid s\right)}_{=\,1}=0
$$

**逐项读**：① 期望是对**动作**取的，$b(s)$ 与动作无关 → 可以提到求和号外；② 剩下的是"概率之和的梯度"，恒为零；③ **所以减去基线只改变方差不改变均值**——它是一类"免费"的改进。

**于是可以写成带基线的形式**：

$$
\nabla_{\theta}J\left(\theta\right)=\mathbb E\left[\sum_{t}\nabla_{\theta}\log\pi_{\theta}\left(a_{t}\mid s_{t}\right)\left(G_{t}-b\left(s_{t}\right)\right)\right]
$$

**逐项读**：① 括号里是"这次的表现比基准好多少"；② $G_t-b$ 就是**优势的样本估计**；③ 取 $b(s)=V^\pi(s)$ 时，方差通常最小——因为此时估计的是"相对平均的好坏"，而不是"绝对好坏"。

**最优基线为什么近似是 $V^\pi$**：最小化方差要解一个加权最小二乘问题，其闭式解

$$
b^{*}\left(s\right)=\frac{\mathbb E\left[\left\|\nabla_{\theta}\log\pi_{\theta}\left(a\mid s\right)\right\|^{2}G_t\right]}{\mathbb E\left[\left\|\nabla_{\theta}\log\pi_{\theta}\left(a\mid s\right)\right\|^{2}\right]}
$$

**逐项读**：① 它是"梯度模长平方加权的回报均值"；② 若梯度模长与回报近似独立，就退化为 $\mathbb E[G_t\mid s]=V^\pi(s)$；③ **实践中直接用 $V^\pi$ 的估计**——这也是"critic"存在的理由（6.6）。

**小结**：基线无偏是"概率归一化"的直接推论，一行就能证。它的用处是把"绝对回报"换成"相对优势"，从而大幅降方差；最优基线的近似就是状态值，这直接把 critic 引进来。

---

### 6.6 Actor-Critic：用 critic 换方差

> **本节回答的问题**：如果 baseline 用 $V$ 的估计，那 $V$ 从哪来？用 TD 误差当优势，偏差又从哪来？

把 baseline 换成**学出来的** $\hat V(s;w)$，并用 TD 误差代替 $G_t-b$，就得到 **Actor-Critic**：

$$
\delta_t=R_{t+1}+\gamma\hat V\left(S_{t+1};w\right)-\hat V\left(S_t;w\right),\qquad
\theta\leftarrow\theta+\alpha_{\theta}\,\delta_t\,\nabla_{\theta}\log\pi_{\theta}\left(A_t\mid S_t\right)
$$

**逐项读**：① $\delta_t$ 就是第 4 章的 TD 误差；② actor（策略）用 $\delta_t$ 加权更新；③ critic（价值）单独用 TD 学 $\hat V$——**两个网络交替更新**。

**为什么 $\delta_t$ 可以当优势用**（这是本章最重要的接缝）：对 $(S_t,A_t)$ 取条件期望

$$
\mathbb E\left[\delta_t\mid S_t=s,A_t=a\right]
=\mathbb E\left[R_{t+1}+\gamma V\left(S_{t+1}\right)\mid s,a\right]-V\left(s\right)
=Q^{\pi}\left(s,a\right)-V^{\pi}\left(s\right)=A^{\pi}\left(s,a\right)
$$

**逐项读**：① 第一项是 $Q^\pi(s,a)$ 的定义（第 2 章）；② 减去 $V^\pi(s)$ 正是优势的定义；③ **所以 TD 误差是优势的无偏估计，前提是 critic 已准**——第 4 章那句"TD 误差就是优势的样本估计"在这里兑现。

| 估计器 | 偏差 | 方差 | 需要什么 |
|---|---|---|---|
| $G_t$（REINFORCE） | 无偏 | 大 | 只跑轨迹 |
| $G_t-\hat V$（baseline） | 无偏（若 $\hat V$ 固定） | 中 | 一个 baseline |
| $\delta_t$（AC） | **有偏**（critic 不准时） | **小** | 准的 critic |

**偏差从哪来**：$\delta_t$ 里的 $\hat V$ 是估计，若它偏离 $V^\pi$，则 $\delta_t$ 的期望也偏离优势——误差量级为 $\gamma\left\|\hat V-V^{\pi}\right\|_\infty$。**这就是 actor-critic 永恒的两难：critic 越准，actor 越稳，但 critic 本身要学。**

> **工程提示**：AC 最常见的失败不是"actor 学不会"，而是"critic 从一开始就不准，于是 $\delta_t$ 全是噪声，actor 被带偏"。所以实践中常给 critic 一个 warm-up 阶段，或对 $\delta_t$ 做归一化（第 7 章）。

**小结**：AC 用"critic 的估计"换"更低的方差"，代价是引入由 critic 精度控制的偏差。$\delta_t$ 等于优势这一条，把第 4 章的 TD 与本章的策略梯度缝在了一起。

---

### 6.7 GAE：把偏差—方差写成一个 $\lambda$

> **本节回答的问题**：$\delta_t$ 只用了 1 步（低方差高偏差）、$G_t$ 用了整条（高方差无偏），能不能连续调？

**先把 TD 误差的定义摆好**（与第 4 章一致）：

$$
\delta_t=R_{t+1}+\gamma\hat V\left(S_{t+1}\right)-\hat V\left(S_t\right)
$$

**逐项读**：① 与第 4 章的 TD 误差完全同形；② 只是把真值 $V$ 换成参数化的 $\hat V$；③ 它是 GAE 的"原子"——所有后续估计都由它加权拼成。

**GAE 的定义**是用**指数加权的 TD 误差和**：

$$
\boxed{\ A_{t}^{\mathrm{GAE}\left(\gamma,\lambda\right)}=\sum_{l=0}^{\infty}\left(\gamma\lambda\right)^{l}\delta_{t+l}\ }
$$

**逐项读**：① 把未来每一步的 TD 误差都累加；② 权重是 $\left(\gamma\lambda\right)^l$，几何衰减；③ $\lambda$ 控制衰减快慢——**这就是"看多远"的旋钮**（与 4.5 节的 TD(λ) 是同一个思想）。

**这个定义等价于"λ-回报减基线"**，两者只差一个代数变形。展开一项就能看出：

$$
\sum_{l=0}^{\infty}\left(\gamma\lambda\right)^{l}\delta_{t+l}
=\underbrace{G_{t}^{\lambda}}_{\text{λ-回报}}-\hat V\left(S_t\right)
$$

**逐项读**：① 左边是可在线累加的形式；② 右边是"λ-回报减当前估计"，也就是**优势的定义形式**；③ 中间那个 $\hat V(S_t)$ 是基线，两边抵消后一致——这就是 telescoping。

**两个极端**恰好是本章已见过的两个估计器：

| $\lambda$ | 权重 $\left(\gamma\lambda\right)^l$ 的行为 | 等价于 | 偏差 | 方差 |
|---|---|---|---|---|
| $0$ | 只有 $l=0$ 一项 | $\delta_t$（AC/TD） | 高（critic 不准时） | **低** |
| $1$ | $\gamma^l$，缓慢衰减 | $G_t-\hat V$（MC） | **无偏** | 高 |
| $0<\lambda<1$ | 中间 | 折中 | 中 | 中 |

**为什么这个旋钮有效**：它把"用估计收口的位置"从一个固定点变成**期望位置**——与 4.5 节的 $\mathbb E[n]=1/(1-\lambda)$ 是同一件事：$\lambda$ 越大，越晚开始用 $\hat V$ 收口，偏差越小、方差越大。

> **工程提示**：LLM RL 里通常 $\gamma=1$（回合制无折扣），此时 GAE 的权重退化为 $\lambda^l$，$\lambda$ 直接就是"信用分配看几个 token/几步"。这就是为什么 PPO 在 LLM 上把 $\lambda$ 当核心超参（第 7 章）。

**小结**：GAE 用 $\lambda$ 把"TD 误差"与"蒙特卡洛回报"连成一条线，并在两端之间提供连续的偏差—方差选择。它的实现只需一次反向累加，是所有现代 actor-critic 的默认优势估计。

---

### 6.8 三种估计器的对照与本章接口

> **本节回答的问题**：把本章的估计器放一起看，它们的关系是什么？

| 估计器 | 公式 | 偏差 | 方差 | 代价 |
|---|---|---|---|---|
| **REINFORCE** | $\nabla\log\pi\cdot G_t$ | 无偏 | 最大 | 必须跑完整轨迹 |
| **Baseline** | $\nabla\log\pi\cdot(G_t-b)$ | 无偏 | 中 | 需要一个 baseline |
| **Actor-Critic** | $\nabla\log\pi\cdot\delta_t$ | 有偏 | 小 | 需要准的 critic |
| **GAE** | $\nabla\log\pi\cdot A^{\mathrm{GAE}}_t$ | 由 $\lambda$ 控制 | 由 $\lambda$ 控制 | 一次反向累加 |

**它们是一条线上的不同位置**，而不是四个独立算法：

$$
\text{REINFORCE}\ \xrightarrow{\ \text{加基线}\ }\ \text{Baseline}\ \xrightarrow{\ \text{基线换成 }\hat V\ }\ \text{AC}\ \xrightarrow{\ \text{多步加权}\ }\ \text{GAE}
$$

**逐项读**：① 四个箭头是四次"加装"；② 前三步都在用**偏差换方差**，最后一步用 $\lambda$ 连续调节；③ 所以本章不是在讲四个算法，而是在讲一条线上的四个位置。

**与前后章的接口**：

| 章 | 关系 |
|---|---|
| 第 2 章 | 优势 $A=Q-V$ 的定义；本章所有估计器都在估它 |
| 第 4 章 | $\delta_t$ 是 TD 误差；6.6 证明它的期望正是优势 |
| 第 5 章 | critic 就是函数逼近；半梯度、目标网络的问题在 critic 上原样存在 |
| **第 7 章** | PPO 拿 GAE 当优势，再用 clip 限制"策略一次能走多远" |
| 第 12 章 | GRPO 用**组内相对回报**替代 critic，从而绕开本章的偏差来源 |

**小结**：本章四类估计器是同一根轴上的四个点，选择它们本质上是在选"**偏差—方差**"的工作点；而 GAE 之所以重要，是因为它把这根轴变成了一个连续参数。

**回填你的账本表**（第 0 章 0.2 节 · 见下表）

**本章对应 L2 行「标准修法」与「方差主源」列**：

```
L2 行「方差主源」：长度、熵、IS 方差 ✓（本章的方差来源在 6.4）
L2 行「标准修法」：序列级 IS、token 级 loss（→第 7 章）；
                  baseline / GAE ✓（本章）
     → 待补：clip 与信赖域（第 7 章）、组内 baseline（第 12 章）
```

---

**本章收束**：① 本章换了优化对象：不估 $Q$，直接对 $J(\theta)$ 求梯度（6.1）；② 推导的核心是轨迹分布的因子分解——**只有策略依赖 $\theta$**，所以环境未知也能算梯度（6.2、6.3）；③ 最朴素的实现 REINFORCE 无偏但方差大（6.4），基线能"免费"降方差且不引入偏差（6.5）；④ 把基线换成学出来的 $V$ 就得到 Actor-Critic，而 TD 误差的期望恰好是优势——它把第 4 章与本章缝在一起（6.6）；⑤ GAE 用 $\lambda$ 把 TD 与 MC 连成连续谱，是实践中默认的优势估计（6.7）；⑥ 与第 7 章的接口是：本章解决了"梯度怎么算"，但没解决"一步能走多远"——那正是 PPO 的 clip 与信赖域要处理的问题。
