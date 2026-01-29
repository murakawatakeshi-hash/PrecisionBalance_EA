//+------------------------------------------------------------------+
// PrecisionBalance_EA v10.03  (GGJ71260)
// - A案BEロック統合（外部2パラメータ）
// - A案：targetIdxは減らさない（戻り指値価格のみ段階調整）
// - 逆行閾値=BE_順行pips / 戻し量=BE補正_追加バッファpips
// - UI: BE(ARMED)は①②のみ、BEL表示なし（静音化）
// - 静音化：BE/BEL系のログをVerbose化（PB_VERBOSE_LOG）
// - BEL同期簡略：MISS/SYNC表示・追跡を実質停止（内部は最小維持）
// - 未決既定：BE成立許容は DynamicBEHitTolPips() を既定採用
//              Stop/Freezeで置けない場合は AdjustLimitPriceToValid で補正し、無理なら静かにスキップ
//+------------------------------------------------------------------+
#property strict
#property version   "10.03"
#property copyright "©2026 PrecisionSystems"
#property link      "https://www.gogojungle.co.jp/users/146908"
#property description "GogoJungle Web Authentication"

//====================================================================
// ★macro redefinition 対策（EA_NAME / PRODUCT_* / PIPM_CACHE_SEC / EPS_ZERO / UI_FONT 等）
//====================================================================
#ifdef EA_NAME
#undef EA_NAME
#endif
#ifdef PRODUCT_ID
#undef PRODUCT_ID
#endif
#ifdef PRODUCT_NAME
#undef PRODUCT_NAME
#endif
#ifdef PIPM_CACHE_SEC
#undef PIPM_CACHE_SEC
#endif
#ifdef EPS_ZERO
#undef EPS_ZERO
#endif
#ifdef JST_OFFSET_SECONDS
#undef JST_OFFSET_SECONDS
#endif
#ifdef UI_FONT
#undef UI_FONT
#endif
#ifdef UI_FONTSIZE
#undef UI_FONTSIZE
#endif
#ifdef CLOSE_TRACK_MAX
#undef CLOSE_TRACK_MAX
#endif
#ifdef CLOSE_RETRY_BASE_SEC
#undef CLOSE_RETRY_BASE_SEC
#endif
#ifdef CLOSE_RETRY_MAX_SEC
#undef CLOSE_RETRY_MAX_SEC
#endif
#ifdef ERR_TRADE_CONTEXT_BUSY
#undef ERR_TRADE_CONTEXT_BUSY
#endif
#ifdef ERR_TRADE_NOT_ALLOWED
#undef ERR_TRADE_NOT_ALLOWED
#endif

//====================================================================
// ★const 定数
//====================================================================
const string EA_NAME       = "PrecisionBalance_EA";
const int    PRODUCT_ID    = 71260;
const string PRODUCT_NAME  = "PrecisionBalance_EA";

const int    PIPM_CACHE_SEC = 10;
const double EPS_ZERO       = 1e-9;

const int    JST_OFFSET_SECONDS = (9*3600);

const string UI_FONT     = "Tahoma";
const int    UI_FONTSIZE = 9;

//====================================================================
// ★静音化：Verboseログ制御
//  - true ならBE/BELなど詳細ログも出す（開発時）
//  - false なら重要ログ/エラーログのみ（運用時）
//====================================================================
const bool PB_VERBOSE_LOG = false;

//====================================================================
// ★内部パラメータ：相場判定（レンジ/トレンド）※extern化しない
//====================================================================
const int    PB_ADX_PERIOD         = 14;
const double PB_ADX_TREND_TH       = 20.0;
const int    PB_EMA_FAST           = 50;
const int    PB_EMA_SLOW           = 200;
const int    PB_REGIME_SHIFT       = 1;

// --- 初回エントリー（トレンド始動）判定用（extern化しない） ---
const double PB_EMA_SPREAD_MIN_PIPS       = 10.0;
const double PB_EMA_SPREAD_GROW_MIN_PIPS  = 0.2;
const double PB_EMA50_SLOPE_MIN_PIPS      = 0.15;
const double PB_BODY_MIN_PIPS             = 4.0;
const double PB_BREAKOUT_BUFFER_PIPS      = 0.3;

//====================================================================
// ★[FIX] BE価格補正は内部パラメータ（extern廃止）
//  - コスト込みBE化のための補正
//====================================================================
const bool   PB_BE_ADD_SPREAD = true;  // 旧: BE補正_スプレッドを加算
const bool   PB_BE_ADD_FEE    = true;  // 旧: BE補正_手数料を加算（←true固定）
const double PB_BE_FIXED_PIPS = 0.0;   // 旧: BE補正_固定pips

// [SAFE] BE ExtraBuf 上限（暴走防止）
const double PB_BE_EXTRA_BUF_MAX_PIPS = 30.0;

// [FIX] BE HIT の「ほぼ建値」判定（pips）
const double PB_BE_HIT_NETPIPS_EPS = 1.0;

// [FIX] BE_LIMIT Pending 再設置（古い/ズレ）対策
const int    PB_BE_LIMIT_STALE_SEC = 300; // 5分

// [CODECHECK FIX] BE hit history reflect grace (sec)
const int    PB_BE_HIT_HISTORY_GRACE_SEC = 120;

//====================================================================
// ★固定値：macro(#define) は使わず enum でコンパイル時定数
//====================================================================
enum PB_CONSTS
{
   PB_CLOSE_TRACK_MAX        = 200,  // 互換用（実質未使用）
   PB_CLOSE_RETRY_BASE_SEC   = 2,
   PB_CLOSE_RETRY_MAX_SEC    = 30,

   PB_ERR_TRADE_CONTEXT_BUSY = 146,
   PB_ERR_TRADE_NOT_ALLOWED  = 4109
};

//====================================================================
// ★UI用：直近のExit理由
//====================================================================
const int EXIT_CAUSE_NONE   = 0;
const int EXIT_CAUSE_TP     = 1;
const int EXIT_CAUSE_RESCUE = 2;
const int EXIT_CAUSE_DDLOCK = 3;

//====================================================================
// 外部パラメータ
//====================================================================
extern string A0 = "──【基本設定】──";
extern int    マジックナンバー        = 95650;
extern double 初期ロット              = 0.01;
extern double 許容スプレッドpips      = 3.0;
extern int    最大ポジション数        = 8;

extern string A1 = "──【TP設定】──";
extern double TP_pips                 = 10.0;

extern string A2 = "──【交互ナンピン設定】──";
extern double 固定ナンピン間隔_pips   = 40.0;
extern double ナンピン間隔倍率        = 1.1;
extern double ナンピン対比率          = 2.0;

extern string A3 = "──【BEロック（建値決済）設定】──";
extern bool   BEを有効にする               = true;     // BEロックを有効にする
extern double BE_順行pips                  = 15.0;     // 発動順行pips / 逆行閾値にも使う（A案）
extern double BE補正_追加バッファpips      = 5.0;      // グリッド補正/戻し量にも使う（A案）

extern string A4 = "──【救済クローズ設定】──";
extern bool   救済クリーンアップを有効にする = true;      // 救済クローズを有効にする
extern int    救済クリーンアップ開始ポジ数   = 5;      // 救済クローズ開始ポジ数
extern double 救済クリーンアップ発動pips     = 0.0;    // 救済クローズ発動負pips
extern double 救済クリーンアップ発動pips倍率 = 1.0;   // 救済クリーンアップ発動pips倍率

extern string A5 = "──【時間フィルター設定（JST）】──";
extern bool   時間フィルターを有効にする = false;
extern int    停止開始_時_JST = 0;
extern int    停止開始_分_JST = 0;
extern int    停止終了_時_JST = 0;
extern int    停止終了_分_JST = 0;

extern string A6 = "──【週末フィルター設定】──";
extern bool   週末フィルターを有効にする = true;

extern string A7 = "──【DDロック設定】──";
extern bool   DDロックを有効にする     = false;
extern double DDロック_金額            = 10000.0;
extern int    DDロック停止_分          = 720;

//====================================================================
// 内部グローバル状態
//====================================================================
double   g_seriesGridPips  = 0.0;
bool     g_closeAllInProgress = false;

int      g_seriesInitRegime = -1;
int      g_seriesInitDir    = -1;

bool     g_pipM_warned     = false;
double   g_pipM_cache      = 0.0;
datetime g_pipM_cache_time = 0;

bool     g_pipM0ExitFallbackWarned  = false;

int      g_lastExitCause     = EXIT_CAUSE_NONE;
datetime g_lastExitCauseTime = 0;
bool     g_darkBG            = true;

// ★初期エントリー待機（トレンド未検知）表示用
string   g_initWaitTag       = "";

// CloseAll スパム抑止（★動的配列化：上限撤廃）
int      g_closeTrackTickets[];
datetime g_closeTrackLast[];
int      g_closeTrackFail[];
int      g_closeTrackCount  = 0;

// ★DDロック状態
bool     g_ddLocked        = false;
datetime g_ddLockUntilGMT  = 0;

double g_belPeakPrice=0.0;
double g_belStepRefPrice=0.0;
int g_belStep=0;
int g_belTargetType=-1;
datetime g_belMissingSince = 0;

//====================================================================
// ★Rescue state（series内で一度だけ）
//====================================================================
bool     g_rescueDoneThisSeries = false;

//====================================================================
// BE / BEL（A案）内部状態
//====================================================================
enum PB_BE_CONSTS { BE_LADDER_MAX = 20 };

double   g_beLadderPrice[BE_LADDER_MAX];
int      g_beLadderType[BE_LADDER_MAX];  // OP_BUY / OP_SELL
int      g_beLadderCount     = 0;
int      g_beTargetIdx       = -1;       // A案：減らさない
double   g_beExtraBufferPips = 0.0;      // n * BE補正_追加バッファpips（上限あり）

// 最新ポジにBE SLを置いた情報（BE成立判定に使う）
// ★A案：1本監視（上書きしない）
int      g_beArmedTicket     = -1;
double   g_beArmedSL         = 0.0;
datetime g_beArmedTime       = 0;

// ★Rescue CloseAll中のUI表示用スナップ（BE armedをStartCloseAllで消すため）
int      g_beArmedTicketSnap = -1;

// BEL（戻り指値）管理（内部：最小維持）
datetime g_beLimitLastPlaceTime  = 0;
double   g_beLimitLastPlacePrice = 0.0;
int      g_beLimitLastPlaceType  = -1;

// ★シリーズ終了検知
int      g_prevPosTotal = 0;

//====================================================================
// 文字列ユーティリティ
//====================================================================
string I2S(int v) { return IntegerToString(v); }
string D2S(double v, int digits) { return DoubleToString(v, digits); }

//------------------------------------------------------------
// [FIX] possible loss of data due to type conversion 対策
//------------------------------------------------------------
string CharToStrSafe(int ch)
{
   int v = ch;
   if(v < 0)      v = 0;
   if(v > 65535)  v = 65535;

   string s = " ";
   ushort u = (ushort)v;
   StringSetChar(s, 0, u);
   return s;
}

string TypeToStr(int t)
{
   if(t==OP_BUY)  return "BUY";
   if(t==OP_SELL) return "SELL";
   return "NA";
}

//====================================================================
// ログ（重要ログ/エラーログ） + Verboseログ
//====================================================================
void Log(string msg)
{
   string line = TimeToString(TimeCurrent(), TIME_SECONDS) + " [" + EA_NAME + "] " + msg;
   Print(line);
}
void LogV(string msg)
{
   if(!PB_VERBOSE_LOG) return;
   Log(msg);
}

//====================================================================
// 入力チェック
//====================================================================
void ValidateInputs()
{
   if(マジックナンバー <= 0) マジックナンバー = 95650;
   if(初期ロット <= 0.0) 初期ロット = 0.01;
   if(許容スプレッドpips < 0.0) 許容スプレッドpips = 0.0;

   if(最大ポジション数 < 1) 最大ポジション数 = 1;
   if(最大ポジション数 > 200) 最大ポジション数 = 200;

   if(固定ナンピン間隔_pips < 0.5) 固定ナンピン間隔_pips = 0.5;

   if(ナンピン間隔倍率 <= 0.0) ナンピン間隔倍率 = 1.0;
   if(ナンピン間隔倍率 < 1.0)  ナンピン間隔倍率 = 1.0;

   if(ナンピン対比率 < 1.0) ナンピン対比率 = 1.0;

   if(TP_pips < 0.0) TP_pips = 0.0;

   if(DDロック_金額 < 0.0) DDロック_金額 = 0.0;
   if(DDロック停止_分 < 1) DDロック停止_分 = 1;

   if(BE_順行pips < 0.0) BE_順行pips = 0.0;
   if(BE補正_追加バッファpips < 0.0) BE補正_追加バッファpips = 0.0;

   // Rescue
   if(救済クリーンアップ開始ポジ数 < 2) 救済クリーンアップ開始ポジ数 = 2;
   if(救済クリーンアップ開始ポジ数 > 最大ポジション数) 救済クリーンアップ開始ポジ数 = 最大ポジション数;
   if(救済クリーンアップ発動pips倍率 <= 0.0) 救済クリーンアップ発動pips倍率 = 1.0;
   if(救済クリーンアップ発動pips倍率 < 1.0)  救済クリーンアップ発動pips倍率 = 1.0;
}

//====================================================================
// 通貨表示
//====================================================================
int CurrencyDigits(string cur)
{
   if(cur=="JPY" || cur=="KRW" || cur=="VND" || cur=="IDR" || cur=="CLP" || cur=="ISK") return 0;
   if(cur=="BHD" || cur=="JOD" || cur=="KWD" || cur=="OMR" || cur=="TND") return 3;
   return 2;
}
string MoneyToStr(double amount)
{
   return DoubleToString(amount, CurrencyDigits(AccountCurrency()));
}

//====================================================================
// カウントダウン（Remain: HH:MM:SS）
//====================================================================
string TwoDigits(int v)
{
   if(v < 0) v = 0;
   if(v < 10) return "0" + I2S(v);
   return I2S(v);
}
string SecToHMS(int sec)
{
   if(sec < 0) sec = 0;
   int hh = sec / 3600;
   int mm = (sec % 3600) / 60;
   int ss = sec % 60;
   return TwoDigits(hh) + ":" + TwoDigits(mm) + ":" + TwoDigits(ss);
}

//====================================================================
// ★相場判定に使う時間足
//====================================================================
int PBRegimeTF() { return Period(); }

//====================================================================
// 共通（pips / spread / time）
//====================================================================
double PipValue()
{
   if(Digits==3 || Digits==5) return Point*10.0;
   return Point;
}

// ... rest of full code from user should continue here
