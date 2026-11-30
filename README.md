# StructHCP: Giải bài toán Chu trình Hamilton bằng SAT–CEGAR nhận biết cấu trúc

> **Khóa luận tốt nghiệp (ĐH Công nghệ – ĐHQGHN, 2026)** — **Vi Văn Quân** (`QH-2022-I/CQ-I-IT1`, Công nghệ thông tin) · **GVHD:** TS. Tô Văn Khánh, ThS. Kiều Văn Tuyên · **Kế thừa nền tảng:** [`TakehideSoh/SAT-based-CEGAR`](https://github.com/TakehideSoh/SAT-based-CEGAR)

## 1. Tổng quan

**StructHCP** là bộ giải chính xác cho bài toán Chu trình Hamilton (HCP) trên đồ thị vô hướng, được cài đặt bằng **Rust** (`src/`) trên nền `RustSAT 0.6.1` và `CaDiCaL` (`rustsat-cadical 0.4.1`). Hệ thống kiểm tra các bộ lọc điều kiện cần tuyến tính $O(|V|+|E|)$, định tuyến đồ thị theo cấu trúc qua bốn nhánh biểu diễn (**Cụm bậc cao** $\to$ **Chuỗi ghép cặp** $\to$ **Đồ thị bậc ba có hướng** $\to$ **Mặc định tổng quát** với co rút đường đi bậc hai và cơ chế dự phòng đầy đủ), cuối cùng kiểm chứng độc lập trên đồ thị gốc bằng `TourVerifier` trước khi kết luận `s SATISFIABLE`. Chi tiết xem tại [`docs/architecture.md`](docs/architecture.md).

## 2. Cấu trúc thư mục

```text
HCP/
├── Cargo.toml       # Cấu hình gói Rust `structhcp` và các thư viện phụ thuộc
├── Cargo.lock       # Khóa phiên bản phụ thuộc phục vụ tái lập bản dựng
├── src/             # Mã nguồn Rust của bộ giải StructHCP
├── tests/           # Bộ kiểm thử đơn vị và kiểm thử tích hợp của bộ giải
├── README.md        # Hướng dẫn cài đặt, chạy thử, demo và kết quả
├── references/      # Các bài báo, luận văn khoa học trích dẫn (PDF)
├── FHCPCS-col/      # 1.001 đồ thị chuẩn FHCP Challenge Set (định dạng .col)
├── data/            # Bảng CSV thời gian chạy các bộ giải đối chiếu
├── results/         # Nhật ký Runlim và nghiệm kiểm chứng của lượt chạy 1.001 đồ thị
├── scripts/         # Kịch bản cài đặt, chạy bộ giải, demo 4 nhánh và benchmark
└── docs/            # Tài liệu kiến trúc mã nguồn (architecture.md)
```

- **Thư viện tái sử dụng:** `rustsat 0.6.1`, `rustsat-cadical 0.4.1` (CaDiCaL 1.9.4), `rayon 1.8`, `clap 3.0.5`, `serde`/`serde_json`, `anyhow`, `log`/`env_logger`, công cụ `Runlim`.
- **Phần tự thiết kế & cài đặt (`src/`):** bốn bộ lọc tuyến tính (`decomp/fast_filters.rs`), co rút đường đi bậc hai $(H, F, \rho)$ và tách cặp đỉnh tùy chọn (`spqr_series.rs`, `spqr_parallel.rs`), nhận diện và mã hóa bốn nhánh (`hub_cluster.rs`, `alternating_pairs.rs`, `directed_cegar.rs`, `cegar_engine.rs`), khôi phục và kiểm chứng (`tour_stitcher.rs`, `tour_verifier.rs`, `pipeline/`).

## 3. Cài đặt & Biên dịch

Yêu cầu Linux có toolchain C/C++ (`gcc`, `g++`, `make`, `cmake`, `pkg-config`, `zlib1g-dev`) và Rust/Cargo:

```bash
chmod +x scripts/*.sh
./scripts/setup_env.sh                 # Dùng --install-deps nếu máy chưa có gcc/g++
# Hoặc biên dịch thủ công:
cargo build --release
```

## 4. Chạy thử & Demo

```bash
# Demo nhanh cả 4 nhánh cấu trúc (graph343, graph74, graph1, graph2) -> demo_output/
./scripts/run_demo.sh

# Giải 1 đồ thị và xuất nghiệm TSPLIB .hcp
./scripts/run_solver.sh -i FHCPCS-col/graph1.col -o demo_output/graph1.hcp --timeout 60

# Chạy theo lô (batch mode)
./scripts/run_solver.sh --batch 1 20 --workers 2 --timeout 10
```

| Tham số (`options.rs`) | Ý nghĩa |
| :--- | :--- |
| `-i, --input <FILE>` | Tệp đồ thị đầu vào định dạng DIMACS `.col` (hoặc truyền positional) |
| `-o, --output-tour <FILE>` | Xuất chu trình đã kiểm chứng theo định dạng TSPLIB `.hcp` |
| `-t, --timeout <SECONDS>` | Giới hạn thời gian thực mỗi đồ thị (mặc định: `1800.0`s) |
| `--batch <START> <END>` | Chạy theo lô trên `FHCPCS-col/graph<ID>.col` |
| `--workers <N>` | Số luồng song song cho `--batch` |
| `--checkpoint <PATH>` | Đường dẫn tệp JSON checkpoint cho `--batch` |

## 5. Kiểm thử & Tái lập thực nghiệm

```bash
cargo test --release --lib
cargo test --release \
  --test test_fast_filters --test test_spqr_series --test test_spqr_parallel \
  --test test_tour_stitcher --test test_tour_verifier --test test_cegar_engine \
  --test test_block_solver --test test_principled_invariance --test test_principled_pipeline \
  --test test_directed_cubic --test test_unified_cli_batch
```

> Lưu ý: không chạy `cargo test` không tham số để kiểm tra nhanh vì `test_11_challenge_regression` giải các đồ thị thách thức lớn với ngưỡng `1.800`s. Chạy benchmark `1.001` đồ thị bằng `./scripts/run_benchmark.sh 1 1001 results/benchmark_full` (hoặc `run_machine1.sh` / `run_machine2.sh`); xem dữ liệu đã lưu tại [`results/README.md`](results/README.md).

## 6. Kết quả chính

- **FHCP Challenge Set (`1.001` đồ thị, `1.800`s, `7.168` MB):** giải **`826 / 1.001`** (so với `741` trên đồ thị gốc), giảm **PAR-2 `32,9%`** (`967,4`s $\to$ `649,4`s); giải **`34 / 51`** đồ thị mà HCup và Cut-set CEGAR cùng bỏ sót (nâng độ phủ hợp nhất lên `984 / 1.001`), gồm `12` nghiệm ngoài hợp SAT và `6` nghiệm ngoài mọi kết quả chính xác đã đối chiếu.
- **Flinders Labeled Cubic (`2.199` đồ thị, $|V| \le 18$, `5`s):** độ chính xác **`100%`** trên cả `1.927` đồ thị phi-Hamilton (`UNSAT`) và `272` đồ thị Hamilton (`SAT`).

## 7. Tài liệu tham khảo & Minh bạch AI

Danh mục 8 bài báo/luận văn PDF trích dẫn xem tại [`references/README.md`](references/README.md). Trong quá trình thực hiện, sinh viên có sử dụng Google Antigravity hỗ trợ rà soát, gỡ lỗi cài đặt, chuẩn hóa tài liệu và kiểm tra ngữ pháp; mọi mô hình toán học, thuật toán cốt lõi, thực nghiệm và kết luận đều do sinh viên trực tiếp thực hiện và chịu trách nhiệm.
