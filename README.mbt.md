# MoonTIN

MoonTIN 检查 LandXML 1.2 地形曲面的测点引用、投影退化和三角面拓扑。

## 安装与构建

本项目使用 `moonc 1.0.0-rc3` 或更高版本。Linux CI 同时测试固定的 RC3 构建和官方 `latest` 工具链。

在已安装 Git 和 C 编译器的 Linux 或 macOS 环境中，执行以下命令即可构建 CLI 并检查随附的地形文件。

```sh
curl -fsSL https://cli.moonbitlang.com/install/unix.sh | bash -s -- '1.0.0-rc3+59b6157b9'
export PATH="$HOME/.moon/bin:$PATH"
moon version --all
git clone https://github.com/Eisem/MoonTin.git
cd MoonTin
moon update
moon check --target native
moon build --target native cmd/main
moon run cmd/main -- check examples/terrain.xml
```

## 快速验证

### 在 MoonBit 中使用

在已有 MoonBit 模块中运行 `moon add eisem/moontin` 安装 [Mooncakes 上的 MoonTIN](https://mooncakes.io/docs/eisem/moontin)。本例只在黑盒测试中使用 MoonTIN。在该包的 `moon.pkg` 中用 `for "test"` 限定导入范围，避免普通构建时报未使用导入的警告。

```mbt nocheck
///|
import {
  "eisem/moontin",
} for "test"
```

将下例保存到该包的 `terrain_test.mbt`，执行 `moon test --target native`。三个顶点依次给出北坐标、东坐标和高程。查询点位于三角形内部，插值高程应为 10.75 米。

```mbt check
///|
test "sample elevation inside a LandXML triangle" {
  let xml =
    #|<LandXML xmlns="http://www.landxml.org/schema/LandXML-1.2" version="1.2">
    #|  <Units><Metric linearUnit="meter"/></Units>
    #|  <Surfaces><Surface name="Ground"><Definition surfType="TIN">
    #|    <Pnts>
    #|      <P id="1">100 200 10</P>
    #|      <P id="2">100 201 11</P>
    #|      <P id="3">101 200 12</P>
    #|    </Pnts>
    #|    <Faces><F>1 2 3</F></Faces>
    #|  </Definition></Surface></Surfaces>
    #|</LandXML>
  let terrain = @moontin.parse(xml)
  assert_true(@moontin.validate(terrain).is_empty())
  let sample = @moontin.sample_elevation(terrain, 100.25, 200.25)
  assert_eq(sample.hits.length(), 1)
  assert_eq(sample.hits[0].elevation, 10.75)
}
```

### 在 Node.js 中使用

在仓库根目录执行 `moon build --target js --release js` 会生成 ES 模块和 TypeScript 类型声明。在 Node.js 24 下，从仓库根目录运行以下 ES 模块即可采样：

```js
import { readFile } from 'node:fs/promises';
import { sampleLandxml } from './_build/js/release/build/js/js.js';

const xml = await readFile('examples/terrain.xml', 'utf8');
const result = JSON.parse(sampleLandxml(xml, 100.25, 200.25));
if (!result.ok) throw new Error(result.error);
console.log(result.value.hits[0].elevation); // 10.75
```

`checkLandxml(xml)` 返回验收报告，`sampleLandxml(xml, northing, easting)` 返回所有命中面，`meshWkt(xml)` 返回三维 TIN 的 WKT。三个函数都接收 XML 文本，返回 JSON 字符串。`ok` 表示调用是否成功完成，验收结论见报告中的 `value.status`。每次调用都会解析所传 XML。

### 原生 CLI

```sh
moon run cmd/main -- check examples/terrain.xml
moon run cmd/main -- check examples/missing-point.xml --format json
moon test --target native
pwsh -NoProfile -File scripts/test-cli.ps1
```

正常样本返回 `0`。悬空引用样本返回 `1`，并报告 `Existing Ground` 曲面的第 `1` 个面引用了不存在的 `99` 号点。输入、参数或文件读取错误返回 `2`。

当前原型支持内联 TIN 点和三角面。CLI 会记录无效点和三角面，并继续验收其余记录。JSON 含曲面边界边数、连通片数及坐标范围。文件验收诊断带打开标签的行号和列号，文本模式输出为 `文件:行:列`，JSON 使用 `location` 对象。行列从 1 开始。使用 `--area-tolerance N` 设置投影面积阈值，单位为文件坐标单位的平方。完整支持矩阵和后续工作见 `DESIGN.md` 与 `TODO.md`。


## 验收选项

- `--strict` 把验收警告视为失败。当前警告包括缺少线性单位和文件中跳过的非 TIN 曲面。
- `--max-diagnostics N` 同时限制记录问题和几何拓扑诊断的输出条数，默认 1000。设为 0 时只保留统计。JSON 中的 `error_count` 和 `warning_count` 是完整计数，`truncated` 表示有详情未输出。
- `--max-input-bytes N` 限制文件大小，默认 16 MiB。CLI 在读取文件内容前检查实际字节数，并以严格 UTF-8 解码。
- `--max-records N` 限制 LandXML 1.2 命名空间中的点与面元素总数，默认 500,000。字节或记录超限时退出 `2`，详情写入 stderr。

### 本地性能基线

Windows 原生 Release 构建处理 160 × 160 合成网格。输入大小为 1,895,456 字节，含 25,600 个点、50,562 个面。一次本地运行含进程启动约 614 ms，运行期间采样到的峰值工作集约 63 MiB。结果为 636 条边界边、1 个连通片。

在单曲面样本中加入 90,000 个无关 `CgPoint` 元素后，文件大小约 3.77 MB。Windows Release 交替运行五次，优化前后 JSON 报告逐字节一致。中位耗时由 509 ms 降至 465 ms，采样峰值工作集由 78.1 MiB 降至 33.9 MiB。上述数据适用于该合成输入和本地环境。

同一 160 × 160 合成网格用于对比连通片统计。Windows Release 交替运行五次，改用并查集后 JSON 报告逐字节一致，中位耗时由 575 ms 降至 542 ms，五次采样中的最大峰值工作集由 72.2 MiB 降至 65.1 MiB。

## 比较两版地形

坐标差和网格高差恰好等于容差时均视为通过。投影面积恰好等于面积阈值时视为退化。正阈值判定会考虑浮点舍入误差，零容差仍按计算值严格比较。网格报告保留未经舍入的高差，判断是否超差请使用 `change` 和 `needs_review`。

```sh
moon run cmd/main -- diff examples/terrain.xml examples/terrain-revised.xml --format json
```

`diff` 按曲面名和测点 ID 比较两版 TIN 文件，报告新增、删除和移动的测点，以及三角面的增删、方向和可见性变化。两份文件的线性单位声明必须相同。测点 ID 重新编号会表现为删除和新增。

`--coordinate-tolerance N` 为每个坐标轴设置比较容差，默认 0。`--max-details N` 限制每个曲面的明细条数，默认 1,000。退出码 `0` 表示无变化，`1` 表示有变化，`2` 表示读取、解析或比较失败。

## 抽查坐标高程

```sh
moon run cmd/main -- sample examples/terrain.xml 100.25 200.25 --format json
```

按 Northing、Easting 输入坐标，返回所有覆盖该点的可见三角面与线性插值高程。坐标和结果沿用文件单位。共享边或重叠曲面可返回多条结果，使用 `--surface NAME` 限定曲面。退出码 `0` 表示有命中，`1` 表示坐标没有可见面覆盖，`2` 表示输入错误。

## 提取直线高程剖面

```sh
moon run cmd/main -- profile examples/terrain.xml 100.25 199.75 100.25 201.25 --format json
```

命令接收起终点的 Northing、Easting 坐标，按沿线距离输出每个可见三角面内的线性高程区间，以及未覆盖区间。重叠或共享边上的多个三角面分别保留。`--surface NAME` 限定曲面。退出码 `0` 表示存在覆盖区段，`1` 表示整条线无覆盖，`2` 表示输入错误。

曲面 JSON 摘要中的 `geometry` 汇总通过几何检查的唯一可见面，包含投影面积、三维面积和最小、最大坡度百分比。面积沿用文件线性单位的平方，重叠三角面各自计入。若计算超出浮点范围，受影响的面积汇总为 `null`，`overflow_faces` 记录局部溢出的面数。

## 导出 TIN 网格

```sh
moon run cmd/main -- export examples/terrain.xml --format ply --local-origin > terrain.ply
```

支持 OBJ 和 ASCII PLY，坐标轴依次为 Easting、Northing、Elevation。导出保留可见面的顶点顺序，以曲面为单位重用同一测点。OBJ 分组和 PLY 面属性记录曲面序号，PLY 还保留面序号。`--local-origin` 减去首个可见面首点的坐标，并在文件注释记录原点。

### 将 LandXML 曲面送入 PostGIS

GIS 数据管道可以用 `build_mesh(...).to_wkt()` 导出三维几何，也可以直接调用 CLI：

```sh
moon run cmd/main -- export examples/terrain.xml --surface "Existing Ground" --format wkt > terrain.wkt
```

示例输出为 `TIN Z (((200 100 10, 201 100 11, 200 101 12, 200 100 10)))`。在 PostgreSQL 客户端中，将 WKT 作为文本参数绑定到 `SELECT ST_GeomFromText($1, $2)`，第二个参数填写已核实的源坐标系 SRID。导出沿用原坐标和单位。WKT 仅包含几何，曲面名、面编号和单位应另存为属性。若启用 `--local-origin`，结果使用局部坐标，入库前需恢复原点。

### 按面导出 CSV

```sh
moon run cmd/main -- export examples/terrain.xml --format csv > terrain.csv
```

每行包含 `surface_number`、`landxml_face_number` 和 `WKT`。前两列是从 1 开始的源曲面序号和面序号，便于回查验收报告。`WKT` 列保存三维三角形，可作为 GIS 工具的几何列。需要在 MoonBit 中逐行写入文件或传给下游时，可调用 `TerrainMesh::visit_wkt_csv_lines`。回调先收到表头，再按网格面顺序收到每行记录。

CSV 默认保留 Easting、Northing、Elevation 和原单位。导入时填写源坐标系。启用 `--local-origin` 后输出为局部坐标，原点可通过库接口的 `TerrainMesh.origin` 取得。

## 批量验收测点高程

```sh
moon run cmd/main -- survey examples/terrain.xml examples/survey-points.json 0.1 --format json
```

测点文件是 JSON 数组，每项包含字符串 `id` 和数值 `northing`、`easting`、`elevation`。容差沿用地形线性单位。若多个可见面覆盖同一测点，所有插值高程都须落在容差内。报告按输入顺序记录每个点的覆盖数、插值范围和偏差最大的面。退出码 `0` 表示全部通过，`1` 表示存在超差或无覆盖测点，`2` 表示输入错误。

容差包含等于阈值的情况。判定会考虑插值和浮点减法的舍入误差，JSON 字段 `max_absolute_error` 记录直接计算的高差。零容差要求计算出的高差为零。用以下斜坡样例复现两个方向的 1 厘米边界，两点均通过，退出码为 `0`。

```sh
moon run cmd/main -- survey examples/survey-threshold.xml examples/survey-threshold-points.json 0.01 --format json
```

## 提取等高线

```sh
moon run cmd/main -- contour examples/terrain.xml 10.5 --level 11.5 --format json
```

每条线沿相邻可见三角面的共享边拼接。分叉点处会拆成独立路径。整面高程与等高线重合时计入 `skipped_flat_faces`，单点接触不会形成路径。退出码 `1` 表示没有线段，`2` 表示输入或计算错误。

## 计算相对基准面的挖填方量

```sh
moon run cmd/main -- volume examples/terrain.xml 11 --format json
```

默认使用指定高程的水平面。`--anchor NORTH EAST` 设置锚点，`--grade NORTH EAST` 设置两个方向的单位坡降系数，即每单位水平距离对应的高程变化。工具切分跨过基准面的可见三角面，对上下两侧分别积分，报告挖方、填方、净挖方和投影面积。方量为文件线性单位的立方。重叠曲面分别计量。

## 回写 LandXML TIN

```sh
moon run cmd/main -- rewrite examples/terrain.xml --timestamp 2026-11-21 09:00:00 --project Road > normalized.xml
```

回写结果包含 MoonTIN 支持的 TIN 曲面、点、面和线性单位。默认保留测点 ID、三角面方向及可见性。`--visible-only` 移除隐藏面及其独用测点，`--renumber-points` 将每个曲面的测点重新编号为连续整数。`--timestamp DATE TIME` 和 `--project NAME` 可为交付文件补充元数据。回写的范围限于 TIN 数据，原文件的坐标参考系统、断裂线、路线及其他扩展元数据不会进入输出。往返测试验证 MoonTIN 可重读输出。

调用方需要连续查询多个坐标时，可以先调用 `build_elevation_index` 建立可见面空间索引，再复用 `ElevationIndex::sample`。查询会跳过包围盒不包含该点的子树，返回与直接扫描相同的命中顺序。

## 采样规则高程网格

```sh
moon run cmd/main -- grid examples/terrain.xml 100 200 2 2 0.75 0.75 --format json
moon run cmd/main -- grid examples/terrain.xml 100 200 2 2 0.75 0.75 --format csv > elevation-points.csv
```

CSV 按行优先顺序输出，每个网格节点占一行。用 `easting` 和 `northing` 作为 GIS 点图层的 X、Y 列，并指定源坐标系。`row` 和 `column` 从 0 开始。`hit_count` 为 0 时两列高程为空，多面覆盖时保留最小和最大高程。选用 CSV 时，CLI 分批输出，MoonBit 调用方也可以用 `ElevationIndex::visit_grid_cells` 逐个处理节点。

参数依次为 Northing 起点、Easting 起点、行数、列数和两个方向的正间距。输出按行排列，行列序号从 0 开始，单次最多采样 100,000 个节点。无覆盖节点的高程为 `null`。多面命中的节点保留命中数和高程范围，便于识别重叠曲面或共享边。退出码 `0` 表示至少一个节点有覆盖，`1` 表示全部无覆盖，`2` 表示输入错误。

### 重复高程查询基准

```sh
moon bench --target native --release --package eisem/moontin --file elevation_index_bench_wbtest.mbt
```

在 Windows 原生 Release 构建下，用包含 19,602 个三角面的 100 × 100 合成地形测量。建立索引平均约 24.02 ms。对同一批 100 个坐标，逐点调用直接扫描接口平均约 333.43 ms，复用已建索引平均约 0.064 ms。直接扫描会在每次调用时重新建立点 ID 表，复用索引的查询时间单列，未计入建索引时间。结果取决于查询分布与包围盒重叠程度。

重复提取同一地形上的多条剖面时，可复用 `ElevationIndex::profile`。它先筛选与测线外接矩形相交的三角面，再按原有算法计算高程区段与缺口。

## 比较两版地形的网格高差

```sh
moon run cmd/main -- grid-diff examples/terrain.xml examples/terrain-revised.xml 100 200 2 2 0.75 0.75 0.1 --format json
```

两个文件使用相同的网格和线性单位。末尾的数值是高差容差，高差按新版减旧版计算。有多个面命中时，报告所有新旧高程组合的高差范围。如果整个范围都在容差之上或之下，就记为升高或降低。范围完全落入容差内时记为通过，其余交叠情况记为待复核。覆盖新增和丢失单独统计。退出码 `0` 表示没有待复核节点，`1` 表示存在超差、覆盖变化或重叠歧义，`2` 表示输入错误。

文本摘要逐点累计结果，详细 JSON 也不需要先保存两张完整高程网格。在两份随附样例上比较 250 × 400 节点，本地 Windows Release 预热后交替测量五次，文本摘要中位耗时由 132 ms 降至 112 ms，五次运行中采样到的最大峰值工作集由 47.9 MiB 降至 8.9 MiB。文本摘要逐字节一致，另一个 2 × 2 样例的详细 JSON 也逐字节一致。

### 流式输出网格高差明细

```sh
moon run cmd/main -- grid-diff examples/terrain.xml examples/terrain-revised.xml 100 200 2 2 0.75 0.75 0.1 --format jsonl
```

JSONL 第一行是 `header`，包含网格参数、单位和容差。随后按行优先顺序输出 `cell` 记录，每条内嵌与普通 JSON 相同的节点对象。最后一条 `summary` 包含完整计数和 `needs_review`。退出码沿用普通格式。消费者应同时检查退出码和末尾的 `summary`，计算中途报错时可能只收到已写出的部分记录。

对两份随附样例计算 250 × 400 个节点，在本地 Windows Release 中预热后交替测量五次，完整 JSON 与 JSONL 的采样峰值工作集分别为 384.0 MiB 和 9.3 MiB，中位耗时分别为 1.83 秒和 2.03 秒。测试将输出重定向到本地文件。
