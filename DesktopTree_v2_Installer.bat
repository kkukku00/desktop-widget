@echo off
setlocal
set "BAT_PATH=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -Command "$lines = [System.IO.File]::ReadAllLines($env:BAT_PATH, [System.Text.Encoding]::UTF8); $idx = [Array]::IndexOf($lines, '###PS_START###'); $code = ($lines[($idx + 1)..($lines.Length - 1)] -join [Environment]::NewLine); & ([scriptblock]::Create($code))"
exit /b
###PS_START###
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$AppName = "DesktopTreeWidgetV2"
$InstallDir = Join-Path $env:LOCALAPPDATA "DesktopTreeWidgetV2"
$ExePath = Join-Path $InstallDir "DesktopTreeV2.exe"
$ShortcutPath = Join-Path ([Environment]::GetFolderPath("Desktop")) "바탕화면 위젯 v2.lnk"
$RegRunPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run"

# 단독 실행 파일(DesktopTree.exe)로 컴파일될 C# 소스 코드 (다크 네이비 & 골드 설정 UI + 부드러운 휠 확대/축소)
$CSharpSource = @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace DesktopTreeWidget
{
    public class OrnamentTheme
    {
        public string Key;
        public string DisplayName;
        public Color PrimaryMain;
        public Color PrimaryDark;
        public Color PrimaryLight;
        public Color SecondaryMain;
        public Color SecondaryDark;
        public Color SecondaryLight;
        public Color BowDark;
        public Color BowMain;
        public Color BowHighlight;
        public Color IcicleColor;
        public Color GiftRibbonColor;
    }

    public struct BaubleSpec
    {
        public float X;
        public float Y;
        public float R;
        public bool IsSecondary;
        public bool IsGlitter;

        public BaubleSpec(float x, float y, float r, bool isSecondary, bool isGlitter)
        {
            X = x;
            Y = y;
            R = r;
            IsSecondary = isSecondary;
            IsGlitter = isGlitter;
        }
    }

    public struct Snowflake
    {
        public float X;
        public float Y;
        public float R;
        public float SpeedY;
        public float SwayAmp;
        public float SwayFreq;
        public float Phase;
        public float Alpha;
    }

    // 다크 네이비 & 골드 컨텍스트 메뉴 렌더러
    public class DarkMenuColorTable : ProfessionalColorTable
    {
        public override Color MenuItemSelected { get { return ColorTranslator.FromHtml("#1B2538"); } }
        public override Color MenuItemSelectedGradientBegin { get { return ColorTranslator.FromHtml("#1B2538"); } }
        public override Color MenuItemSelectedGradientEnd { get { return ColorTranslator.FromHtml("#1B2538"); } }
        public override Color MenuItemBorder { get { return ColorTranslator.FromHtml("#B8913D"); } }
        public override Color ToolStripDropDownBackground { get { return ColorTranslator.FromHtml("#0D131E"); } }
        public override Color MenuBorder { get { return ColorTranslator.FromHtml("#2B374C"); } }
        public override Color ImageMarginGradientBegin { get { return ColorTranslator.FromHtml("#0D131E"); } }
        public override Color ImageMarginGradientMiddle { get { return ColorTranslator.FromHtml("#0D131E"); } }
        public override Color ImageMarginGradientEnd { get { return ColorTranslator.FromHtml("#0D131E"); } }
        public override Color SeparatorDark { get { return ColorTranslator.FromHtml("#1F2A3C"); } }
        public override Color SeparatorLight { get { return ColorTranslator.FromHtml("#1F2A3C"); } }
        public override Color CheckBackground { get { return ColorTranslator.FromHtml("#2A2416"); } }
        public override Color CheckSelectedBackground { get { return ColorTranslator.FromHtml("#3A301B"); } }
    }

    public class DarkMenuRenderer : ToolStripProfessionalRenderer
    {
        public DarkMenuRenderer() : base(new DarkMenuColorTable()) { }

        protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e)
        {
            e.TextColor = e.Item.Selected ? ColorTranslator.FromHtml("#F4D484") : ColorTranslator.FromHtml("#DCE4F0");
            base.OnRenderItemText(e);
        }

        protected override void OnRenderItemCheck(ToolStripItemImageRenderEventArgs e)
        {
            e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
            Rectangle r = e.ImageRectangle;
            using (Pen p = new Pen(ColorTranslator.FromHtml("#E0B65C"), 2f))
            {
                e.Graphics.DrawLines(p, new Point[]
                {
                    new Point(r.Left + 3, r.Top + r.Height / 2),
                    new Point(r.Left + r.Width / 2 - 1, r.Bottom - 4),
                    new Point(r.Right - 3, r.Top + 4)
                });
            }
        }
    }

    // 커스텀 골드 슬라이더 컨트롤
    public class GoldSlider : Control
    {
        private float minVal = 0f;
        private float maxVal = 100f;
        private float val = 100f;
        private bool dragging = false;
        private bool hovered = false;

        public event EventHandler ValueChanged;

        public float Minimum { get { return minVal; } set { minVal = value; Invalidate(); } }
        public float Maximum { get { return maxVal; } set { maxVal = value; Invalidate(); } }
        public float Value
        {
            get { return val; }
            set
            {
                float c = Math.Max(minVal, Math.Min(maxVal, value));
                if (Math.Abs(c - val) > 0.001f)
                {
                    val = c;
                    Invalidate();
                    if (ValueChanged != null) ValueChanged(this, EventArgs.Empty);
                }
            }
        }

        public void SetValueSilent(float value)
        {
            float c = Math.Max(minVal, Math.Min(maxVal, value));
            if (Math.Abs(c - val) > 0.001f)
            {
                val = c;
                Invalidate();
            }
        }

        public GoldSlider()
        {
            this.SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            this.Height = 24;
            this.Cursor = Cursors.Hand;
        }

        private void UpdateFromMouse(int x)
        {
            int pad = 8;
            int trackW = Math.Max(1, this.Width - pad * 2);
            float ratio = (float)(x - pad) / trackW;
            ratio = Math.Max(0f, Math.Min(1f, ratio));
            this.Value = minVal + ratio * (maxVal - minVal);
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (e.Button == MouseButtons.Left)
            {
                dragging = true;
                UpdateFromMouse(e.X);
            }
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            if (dragging) UpdateFromMouse(e.X);
        }

        protected override void OnMouseUp(MouseEventArgs e)
        {
            base.OnMouseUp(e);
            dragging = false;
        }

        protected override void OnMouseEnter(EventArgs e)
        {
            base.OnMouseEnter(e);
            hovered = true;
            Invalidate();
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            base.OnMouseLeave(e);
            hovered = false;
            Invalidate();
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.Clear(this.Parent != null ? this.Parent.BackColor : ColorTranslator.FromHtml("#0B1019"));

            int pad = 8;
            int cy = this.Height / 2;
            int trackW = Math.Max(1, this.Width - pad * 2);
            float ratio = (maxVal > minVal) ? (val - minVal) / (maxVal - minVal) : 0f;
            float thumbX = pad + ratio * trackW;

            // 비활성 트랙
            using (Pen bgPen = new Pen(ColorTranslator.FromHtml("#1E2838"), 4f))
            {
                bgPen.StartCap = LineCap.Round;
                bgPen.EndCap = LineCap.Round;
                g.DrawLine(bgPen, pad, cy, pad + trackW, cy);
            }

            // 활성 골드 트랙
            if (thumbX > pad + 1)
            {
                using (LinearGradientBrush gb = new LinearGradientBrush(
                    new PointF(pad, cy), new PointF(Math.Max(pad + 2, thumbX), cy),
                    ColorTranslator.FromHtml("#9E772E"), ColorTranslator.FromHtml("#E4BC63")))
                using (Pen fillPen = new Pen(gb, 4.2f))
                {
                    fillPen.StartCap = LineCap.Round;
                    fillPen.EndCap = LineCap.Round;
                    g.DrawLine(fillPen, pad, cy, thumbX, cy);
                }
            }

            // 골드 원형 노브
            float r = (hovered || dragging) ? 6.8f : 6.0f;
            if (hovered || dragging)
            {
                using (SolidBrush glow = new SolidBrush(Color.FromArgb(65, 232, 188, 96)))
                    g.FillEllipse(glow, thumbX - r - 3f, cy - r - 3f, (r + 3f) * 2f, (r + 3f) * 2f);
            }
            using (SolidBrush thumbBrush = new SolidBrush(ColorTranslator.FromHtml("#ECC770")))
            using (Pen rimPen = new Pen(ColorTranslator.FromHtml("#8C6720"), 1f))
            {
                g.FillEllipse(thumbBrush, thumbX - r, cy - r, r * 2f, r * 2f);
                g.DrawEllipse(rimPen, thumbX - r, cy - r, r * 2f, r * 2f);
            }
        }
    }

    // 커스텀 골드 캡슐 토글 스위치
    public class GoldToggle : Control
    {
        private bool isChecked = false;
        public event EventHandler CheckedChanged;

        public bool Checked
        {
            get { return isChecked; }
            set
            {
                if (isChecked != value)
                {
                    isChecked = value;
                    Invalidate();
                    if (CheckedChanged != null) CheckedChanged(this, EventArgs.Empty);
                }
            }
        }

        public void SetCheckedSilent(bool value)
        {
            if (isChecked != value)
            {
                isChecked = value;
                Invalidate();
            }
        }

        public GoldToggle()
        {
            this.SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            this.Size = new Size(44, 22);
            this.Cursor = Cursors.Hand;
        }

        protected override void OnClick(EventArgs e)
        {
            base.OnClick(e);
            this.Checked = !this.Checked;
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.Clear(this.Parent != null ? this.Parent.BackColor : ColorTranslator.FromHtml("#0B1019"));

            int h = this.Height - 2;
            int w = this.Width - 2;
            using (GraphicsPath path = new GraphicsPath())
            {
                path.AddArc(1, 1, h, h, 90, 180);
                path.AddArc(w - h + 1, 1, h, h, 270, 180);
                path.CloseFigure();

                if (isChecked)
                {
                    using (LinearGradientBrush b = new LinearGradientBrush(new Rectangle(1, 1, w, h),
                        ColorTranslator.FromHtml("#C7983E"), ColorTranslator.FromHtml("#E0B65E"), LinearGradientMode.Horizontal))
                        g.FillPath(b, path);
                }
                else
                {
                    using (SolidBrush b = new SolidBrush(ColorTranslator.FromHtml("#141C2A")))
                        g.FillPath(b, path);
                    using (Pen p = new Pen(ColorTranslator.FromHtml("#3A485E"), 1.2f))
                        g.DrawPath(p, path);
                }
            }

            int knobSize = h - 4;
            int knobX = isChecked ? (w - knobSize - 2) : 3;
            int knobY = 3;
            using (SolidBrush knob = new SolidBrush(Color.White))
                g.FillEllipse(knob, knobX, knobY, knobSize, knobSize);
        }
    }

    // 다크 네이비 드롭다운 선택 박스
    public class DarkDropdown : Control
    {
        private readonly List<KeyValuePair<string, string>> items = new List<KeyValuePair<string, string>>();
        private string selectedKey = "";
        private string selectedLabel = "";
        private bool hovered = false;
        private readonly ContextMenuStrip popup = new ContextMenuStrip();

        public event EventHandler SelectedChanged;
        public string SelectedKey { get { return selectedKey; } }

        public DarkDropdown()
        {
            this.SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            this.Size = new Size(195, 32);
            this.Cursor = Cursors.Hand;
            this.Font = new Font("맑은 고딕", 9.0f);
            popup.Renderer = new DarkMenuRenderer();
            popup.ShowImageMargin = true;
        }

        public void AddItem(string key, string label)
        {
            items.Add(new KeyValuePair<string, string>(key, label));
            ToolStripMenuItem mi = new ToolStripMenuItem(label);
            mi.Tag = key;
            mi.Click += (s, e) =>
            {
                SelectKey(key, true);
            };
            popup.Items.Add(mi);
        }

        public void SelectKey(string key, bool raiseEvent)
        {
            foreach (KeyValuePair<string, string> kv in items)
            {
                if (kv.Key == key)
                {
                    selectedKey = kv.Key;
                    selectedLabel = kv.Value;
                    break;
                }
            }
            foreach (ToolStripItem tsi in popup.Items)
            {
                ToolStripMenuItem mi = tsi as ToolStripMenuItem;
                if (mi != null) mi.Checked = ((string)mi.Tag == selectedKey);
            }
            Invalidate();
            if (raiseEvent && SelectedChanged != null) SelectedChanged(this, EventArgs.Empty);
        }

        protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); hovered = true; Invalidate(); }
        protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); hovered = false; Invalidate(); }

        protected override void OnClick(EventArgs e)
        {
            base.OnClick(e);
            popup.MinimumSize = new Size(this.Width, 0);
            popup.Show(this, new Point(0, this.Height + 2));
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.Clear(this.Parent != null ? this.Parent.BackColor : ColorTranslator.FromHtml("#0B1019"));

            Rectangle rect = new Rectangle(0, 0, this.Width - 1, this.Height - 1);
            using (SolidBrush bg = new SolidBrush(ColorTranslator.FromHtml(hovered ? "#131C2B" : "#0E1522")))
            using (Pen border = new Pen(ColorTranslator.FromHtml(hovered ? "#8A6D33" : "#2D394D"), 1f))
            {
                g.FillRectangle(bg, rect);
                g.DrawRectangle(border, rect);
            }

            Rectangle textRect = new Rectangle(10, 0, this.Width - 30, this.Height);
            TextRenderer.DrawText(g, selectedLabel, this.Font, textRect, ColorTranslator.FromHtml("#E5ECF6"),
                TextFormatFlags.VerticalCenter | TextFormatFlags.Left | TextFormatFlags.EndEllipsis);

            int cx = this.Width - 15;
            int cy = this.Height / 2;
            using (Pen chev = new Pen(ColorTranslator.FromHtml("#9AA7BC"), 1.4f))
            {
                g.DrawLine(chev, cx - 4, cy - 2, cx, cy + 2);
                g.DrawLine(chev, cx, cy + 2, cx + 4, cy - 2);
            }
        }
    }

    // 첨부 이미지 스타일의 다크 네이비 & 골드 설정 창
    public class SettingsForm : Form
    {
        private readonly TreeWidgetForm ownerTree;
        private GoldSlider sldSize;
        private Label lblSizeVal;
        private GoldSlider sldBright;
        private Label lblBrightVal;
        private GoldSlider sldSnowAmt;
        private Label lblSnowAmtVal;
        private GoldSlider sldSpeed;
        private Label lblSpeedVal;
        private GoldSlider sldTreeSnow;
        private Label lblTreeSnowVal;
        private GoldSlider sldRotSpeed;
        private Label lblRotSpeedVal;
        private DarkDropdown ddObject;
        private DarkDropdown ddTheme;
        private DarkDropdown ddLight;
        private DarkDropdown ddEffect;
        private GoldToggle tglSnow;
        private GoldToggle tglTreeSnow;
        private GoldToggle tglRotate;
        private GoldToggle tglTopMost;
        private GoldToggle tglWheel;
        private GoldToggle tglLantern;
        private Label btnUpdate;
        private Label lblHint;

        private bool draggingWindow = false;
        private Point dragOrigin;

        public SettingsForm(TreeWidgetForm tree)
        {
            this.ownerTree = tree;
            this.Text = "트리 위젯 설정";
            this.FormBorderStyle = FormBorderStyle.None;
            this.StartPosition = FormStartPosition.Manual;
            this.Size = new Size(560, 480);
            this.BackColor = ColorTranslator.FromHtml("#0B1019");
            this.ForeColor = ColorTranslator.FromHtml("#E6EDF7");
            this.Font = new Font("맑은 고딕", 9.5f);
            this.TopMost = true;
            this.ShowInTaskbar = false;
            this.DoubleBuffered = true;

            BuildUI();
            SyncFromTree();
        }

        private void BuildUI()
        {
            // 상단 드래그 헤더 + v2 오브젝트 선택기
            Label lblTitle = new Label
            {
                Text = "설정 v" + TreeWidgetForm.APP_VERSION,
                Font = new Font("맑은 고딕", 12.5f, FontStyle.Bold),
                ForeColor = ColorTranslator.FromHtml("#F0F4FA"),
                Location = new Point(22, 16),
                AutoSize = true
            };
            this.Controls.Add(lblTitle);

            Label lblObj = new Label
            {
                Text = "오브젝트",
                Font = new Font("맑은 고딕", 8.8f, FontStyle.Bold),
                ForeColor = ColorTranslator.FromHtml("#ECC770"),
                Location = new Point(296, 20),
                AutoSize = true
            };
            this.Controls.Add(lblObj);

            ddObject = new DarkDropdown { Location = new Point(358, 14), Size = new Size(150, 28) };
            ddObject.AddItem("tree", "크리스마스 트리");
            ddObject.AddItem("ferris", "대관람차");
            ddObject.SelectedChanged += (s, e) => { ownerTree.SetObjectType(ddObject.SelectedKey); };
            this.Controls.Add(ddObject);

            Label btnClose = new Label
            {
                Text = "✕",
                Font = new Font("맑은 고딕", 11f, FontStyle.Regular),
                ForeColor = ColorTranslator.FromHtml("#8C99AE"),
                Location = new Point(this.Width - 38, 15),
                Size = new Size(26, 26),
                TextAlign = ContentAlignment.MiddleCenter,
                Cursor = Cursors.Hand
            };
            btnClose.MouseEnter += (s, e) => { btnClose.ForeColor = ColorTranslator.FromHtml("#ECC770"); };
            btnClose.MouseLeave += (s, e) => { btnClose.ForeColor = ColorTranslator.FromHtml("#8C99AE"); };
            btnClose.Click += (s, e) => { this.Hide(); };
            this.Controls.Add(btnClose);

            // 2x3 골드 슬라이더 영역
            AddSliderRow("크기", 22, 62, 60, 160, out sldSize, out lblSizeVal);
            sldSize.ValueChanged += (s, e) =>
            {
                lblSizeVal.Text = ((int)Math.Round(sldSize.Value)).ToString() + "%";
                ownerTree.SetTargetScaleFromUI(sldSize.Value / 100f);
            };

            AddSliderRow("조명 밝기", 296, 62, 30, 150, out sldBright, out lblBrightVal);
            sldBright.ValueChanged += (s, e) =>
            {
                lblBrightVal.Text = ((int)Math.Round(sldBright.Value)).ToString() + "%";
                ownerTree.SetBrightness(sldBright.Value / 100f);
            };

            AddSliderRow("효과 양", 22, 100, 10, 100, out sldSnowAmt, out lblSnowAmtVal);
            sldSnowAmt.ValueChanged += (s, e) =>
            {
                lblSnowAmtVal.Text = ((int)Math.Round(sldSnowAmt.Value)).ToString() + "%";
                ownerTree.SetSnowAmount(sldSnowAmt.Value / 100f);
            };

            AddSliderRow("반짝임 속도", 296, 100, 40, 180, out sldSpeed, out lblSpeedVal);
            sldSpeed.ValueChanged += (s, e) =>
            {
                lblSpeedVal.Text = ((int)Math.Round(sldSpeed.Value)).ToString() + "%";
                ownerTree.SetAnimSpeed(sldSpeed.Value / 100f);
            };

            // 3번째 줄 2열 골드 슬라이더: 눈 쌓임 정도 / 회전 속도
            AddSliderRow("눈 쌓임 정도", 22, 138, 0, 100, out sldTreeSnow, out lblTreeSnowVal);
            sldTreeSnow.ValueChanged += (s, e) =>
            {
                int v = (int)Math.Round(sldTreeSnow.Value);
                lblTreeSnowVal.Text = v.ToString() + "%";
                if (v > 0 && !tglTreeSnow.Checked) tglTreeSnow.SetCheckedSilent(true);
                ownerTree.SetTreeSnowLevel(v / 100f);
            };

            AddSliderRow("회전 속도", 296, 138, 0, 200, out sldRotSpeed, out lblRotSpeedVal);
            sldRotSpeed.ValueChanged += (s, e) =>
            {
                int v = (int)Math.Round(sldRotSpeed.Value);
                lblRotSpeedVal.Text = v.ToString() + "%";
                if (v > 0 && !tglRotate.Checked) tglRotate.SetCheckedSilent(true);
                ownerTree.SetRotateSpeed(v / 100f);
            };

            // 드롭다운 영역 (색상 / 조명 / 배경 효과 — 3단 깔끔 배치)
            Label lblTheme = new Label
            {
                Text = "색상",
                Font = new Font("맑은 고딕", 8.8f, FontStyle.Bold),
                ForeColor = ColorTranslator.FromHtml("#DCE4F0"),
                Location = new Point(22, 198),
                AutoSize = true
            };
            this.Controls.Add(lblTheme);

            ddTheme = new DarkDropdown { Location = new Point(56, 192), Size = new Size(134, 30) };
            ddTheme.AddItem("default", "기본 (레드 & 골드)");
            ddTheme.AddItem("gold", "금색 (로열 골드)");
            ddTheme.AddItem("white", "흰색 (스노우 화이트)");
            ddTheme.AddItem("purple", "보라색 (로열 퍼플)");
            ddTheme.AddItem("blue", "파란색 (윈터 블루)");
            ddTheme.SelectedChanged += (s, e) => { ownerTree.SetTheme(ddTheme.SelectedKey); };
            this.Controls.Add(ddTheme);

            Label lblLight = new Label
            {
                Text = "조명",
                Font = new Font("맑은 고딕", 8.8f, FontStyle.Bold),
                ForeColor = ColorTranslator.FromHtml("#DCE4F0"),
                Location = new Point(200, 198),
                AutoSize = true
            };
            this.Controls.Add(lblLight);

            ddLight = new DarkDropdown { Location = new Point(234, 192), Size = new Size(138, 30) };
            ddLight.AddItem("warm", "웜화이트 반짝임");
            ddLight.AddItem("multicolor", "멀티컬러 파티");
            ddLight.AddItem("aurora", "오색 웨이브");
            ddLight.AddItem("candle", "은은한 촛불 숨결");
            ddLight.AddItem("twinkle", "화이트 별빛 스파클");
            ddLight.SelectedChanged += (s, e) => { ownerTree.SetLightStyle(ddLight.SelectedKey); };
            this.Controls.Add(ddLight);

            Label lblEffect = new Label
            {
                Text = "배경",
                Font = new Font("맑은 고딕", 8.8f, FontStyle.Bold),
                ForeColor = ColorTranslator.FromHtml("#DCE4F0"),
                Location = new Point(382, 198),
                AutoSize = true
            };
            this.Controls.Add(lblEffect);

            ddEffect = new DarkDropdown { Location = new Point(416, 192), Size = new Size(122, 30) };
            ddEffect.AddItem("snow", "눈 내리기");
            ddEffect.AddItem("cherry", "벚꽃 비");
            ddEffect.AddItem("bubble", "비누방울");
            ddEffect.AddItem("meteor", "유성우");
            ddEffect.SelectedChanged += (s, e) => { ownerTree.SetEffectStyle(ddEffect.SelectedKey); };
            this.Controls.Add(ddEffect);

            // 2x3 골드 토글 스위치 영역
            AddToggleRow("배경 효과", "눈 · 벚꽃 비 · 비누방울 · 유성우 효과를 표시합니다", 22, 242, out tglSnow);
            tglSnow.CheckedChanged += (s, e) => { ownerTree.SetSnowEnabled(tglSnow.Checked); };

            AddToggleRow("트리 위 눈 쌓임", "가지와 소품·곤돌라 위에 눈이 소복이 얹힙니다", 296, 242, out tglTreeSnow);
            tglTreeSnow.CheckedChanged += (s, e) => { ownerTree.SetTreeSnowEnabled(tglTreeSnow.Checked); };

            AddToggleRow("회전", "오브젝트가 부드럽게 회전합니다", 22, 300, out tglRotate);
            tglRotate.CheckedChanged += (s, e) => { ownerTree.SetRotateEnabled(tglRotate.Checked); };

            AddToggleRow("랜턴 촛불 효과", "양쪽 캔들 랜턴 불빛이 은은하게 일렁입니다", 296, 300, out tglLantern);
            tglLantern.CheckedChanged += (s, e) => { ownerTree.SetLanternEnabled(tglLantern.Checked); };

            AddToggleRow("항상 위 고정", "다른 창 위에도 트리를 띄워 둡니다", 22, 358, out tglTopMost);
            tglTopMost.CheckedChanged += (s, e) => { ownerTree.SetTopMostEnabled(tglTopMost.Checked); };

            AddToggleRow("휠 크기 조절", "트리 위에서 마우스 휠로 부드럽게 크기 변경", 296, 358, out tglWheel);
            tglWheel.CheckedChanged += (s, e) => { ownerTree.SetWheelResizeEnabled(tglWheel.Checked); };

            // 하단 안내 및 업데이트 / 초기화 / 종료 버튼
            lblHint = new Label
            {
                Text = "팁: 드래그 이동 · 휠 크기 조절 · 자동 업데이트 지원",
                Font = new Font("맑은 고딕", 8.0f),
                ForeColor = ColorTranslator.FromHtml("#6E7B90"),
                Location = new Point(22, 436),
                Size = new Size(256, 18)
            };
            this.Controls.Add(lblHint);

            btnUpdate = new Label
            {
                Text = "업데이트 확인",
                Font = new Font("맑은 고딕", 8.2f, FontStyle.Bold),
                ForeColor = ColorTranslator.FromHtml("#ECC770"),
                BackColor = ColorTranslator.FromHtml("#141C2A"),
                Location = new Point(this.Width - 274, 430),
                Size = new Size(96, 26),
                TextAlign = ContentAlignment.MiddleCenter,
                Cursor = Cursors.Hand
            };
            btnUpdate.Paint += (s, e) =>
            {
                Color bc = ownerTree.HasUpdate ? ColorTranslator.FromHtml("#E0B65C") : ColorTranslator.FromHtml("#5A4A26");
                using (Pen p = new Pen(bc, 1f))
                    e.Graphics.DrawRectangle(p, 0, 0, btnUpdate.Width - 1, btnUpdate.Height - 1);
            };
            btnUpdate.Click += (s, e) =>
            {
                if (ownerTree.IsUpdating) return;
                if (ownerTree.HasUpdate)
                {
                    ownerTree.StartSelfUpdate();
                }
                else
                {
                    btnUpdate.Text = "확인 중...";
                    ownerTree.CheckForUpdatesAsync(true);
                }
            };
            this.Controls.Add(btnUpdate);

            Label btnReset = new Label
            {
                Text = "초기화",
                Font = new Font("맑은 고딕", 8.5f),
                ForeColor = ColorTranslator.FromHtml("#DCE4F0"),
                BackColor = ColorTranslator.FromHtml("#141C2A"),
                Location = new Point(this.Width - 170, 430),
                Size = new Size(66, 26),
                TextAlign = ContentAlignment.MiddleCenter,
                Cursor = Cursors.Hand
            };
            btnReset.Paint += (s, e) =>
            {
                using (Pen p = new Pen(ColorTranslator.FromHtml("#334157"), 1f))
                    e.Graphics.DrawRectangle(p, 0, 0, btnReset.Width - 1, btnReset.Height - 1);
            };
            btnReset.MouseEnter += (s, e) => { btnReset.ForeColor = ColorTranslator.FromHtml("#ECC770"); };
            btnReset.MouseLeave += (s, e) => { btnReset.ForeColor = ColorTranslator.FromHtml("#DCE4F0"); };
            btnReset.Click += (s, e) =>
            {
                ownerTree.ResetDefaults();
                SyncFromTree();
            };
            this.Controls.Add(btnReset);

            Label btnExitWidget = new Label
            {
                Text = "위젯 종료",
                Font = new Font("맑은 고딕", 8.5f),
                ForeColor = ColorTranslator.FromHtml("#B9C5D8"),
                BackColor = ColorTranslator.FromHtml("#141C2A"),
                Location = new Point(this.Width - 96, 430),
                Size = new Size(74, 26),
                TextAlign = ContentAlignment.MiddleCenter,
                Cursor = Cursors.Hand
            };
            btnExitWidget.Paint += (s, e) =>
            {
                using (Pen p = new Pen(ColorTranslator.FromHtml("#2F3B4F"), 1f))
                    e.Graphics.DrawRectangle(p, 0, 0, btnExitWidget.Width - 1, btnExitWidget.Height - 1);
            };
            btnExitWidget.MouseEnter += (s, e) => { btnExitWidget.ForeColor = ColorTranslator.FromHtml("#F87171"); };
            btnExitWidget.MouseLeave += (s, e) => { btnExitWidget.ForeColor = ColorTranslator.FromHtml("#B9C5D8"); };
            btnExitWidget.Click += (s, e) => { Application.Exit(); };
            this.Controls.Add(btnExitWidget);

            // 창 드래그 지원
            this.MouseDown += (s, e) =>
            {
                if (e.Button == MouseButtons.Left) { draggingWindow = true; dragOrigin = e.Location; }
            };
            this.MouseMove += (s, e) =>
            {
                if (draggingWindow) this.Location = new Point(this.Left + e.X - dragOrigin.X, this.Top + e.Y - dragOrigin.Y);
            };
            this.MouseUp += (s, e) => { if (e.Button == MouseButtons.Left) draggingWindow = false; };
        }

        private void AddSliderRow(string title, int x, int y, float min, float max, out GoldSlider slider, out Label valLabel)
        {
            Label lbl = new Label
            {
                Text = title,
                Font = new Font("맑은 고딕", 9.0f),
                ForeColor = ColorTranslator.FromHtml("#D5DEEB"),
                Location = new Point(x, y + 2),
                Size = new Size(74, 20)
            };
            this.Controls.Add(lbl);

            slider = new GoldSlider
            {
                Minimum = min,
                Maximum = max,
                Location = new Point(x + 74, y),
                Size = new Size(124, 24)
            };
            this.Controls.Add(slider);

            valLabel = new Label
            {
                Text = "100%",
                Font = new Font("맑은 고딕", 9.0f),
                ForeColor = ColorTranslator.FromHtml("#A6B4C8"),
                Location = new Point(x + 200, y + 2),
                Size = new Size(42, 20),
                TextAlign = ContentAlignment.MiddleRight
            };
            this.Controls.Add(valLabel);
        }

        private void AddToggleRow(string title, string sub, int x, int y, out GoldToggle toggle)
        {
            Label lbl = new Label
            {
                Text = title,
                Font = new Font("맑은 고딕", 9.5f, FontStyle.Bold),
                ForeColor = ColorTranslator.FromHtml("#E6EDF7"),
                Location = new Point(x, y),
                AutoSize = true
            };
            this.Controls.Add(lbl);

            Label lblSub = new Label
            {
                Text = sub,
                Font = new Font("맑은 고딕", 7.8f),
                ForeColor = ColorTranslator.FromHtml("#6E7B90"),
                Location = new Point(x, y + 21),
                Size = new Size(192, 28)
            };
            this.Controls.Add(lblSub);

            toggle = new GoldToggle { Location = new Point(x + 198, y + 6) };
            this.Controls.Add(toggle);
        }

        public void SyncFromTree()
        {
            int sizePct = (int)Math.Round(ownerTree.TargetScale * 100f);
            sldSize.SetValueSilent(sizePct);
            lblSizeVal.Text = sizePct.ToString() + "%";

            int bPct = (int)Math.Round(ownerTree.LightBrightness * 100f);
            sldBright.SetValueSilent(bPct);
            lblBrightVal.Text = bPct.ToString() + "%";

            int snPct = (int)Math.Round(ownerTree.SnowAmount * 100f);
            sldSnowAmt.SetValueSilent(snPct);
            lblSnowAmtVal.Text = snPct.ToString() + "%";

            int spPct = (int)Math.Round(ownerTree.AnimSpeed * 100f);
            sldSpeed.SetValueSilent(spPct);
            lblSpeedVal.Text = spPct.ToString() + "%";

            int tsPct = (int)Math.Round(ownerTree.TreeSnowLevel * 100f);
            sldTreeSnow.SetValueSilent(tsPct);
            lblTreeSnowVal.Text = tsPct.ToString() + "%";

            int rtPct = (int)Math.Round(ownerTree.RotateSpeed * 100f);
            sldRotSpeed.SetValueSilent(rtPct);
            lblRotSpeedVal.Text = rtPct.ToString() + "%";

            ddObject.SelectKey(ownerTree.CurrentObjectType, false);
            ddTheme.SelectKey(ownerTree.CurrentThemeKey, false);
            ddLight.SelectKey(ownerTree.CurrentLightStyle, false);
            ddEffect.SelectKey(ownerTree.CurrentEffectStyle, false);

            tglSnow.SetCheckedSilent(ownerTree.SnowEnabled);
            tglTreeSnow.SetCheckedSilent(ownerTree.TreeSnowEnabled);
            tglRotate.SetCheckedSilent(ownerTree.RotateEnabled);
            tglTopMost.SetCheckedSilent(ownerTree.TopMost);
            tglWheel.SetCheckedSilent(ownerTree.WheelResizeEnabled);
            tglLantern.SetCheckedSilent(ownerTree.LanternEnabled);
            UpdateVersionUI();
        }

        public void UpdateVersionUI()
        {
            if (btnUpdate == null) return;
            if (ownerTree.IsUpdating)
            {
                btnUpdate.Text = "업데이트 중...";
                btnUpdate.BackColor = ColorTranslator.FromHtml("#1A2436");
                btnUpdate.ForeColor = ColorTranslator.FromHtml("#ECC770");
                lblHint.Text = "최신 버전을 다운로드하고 설치하는 중입니다...";
            }
            else if (ownerTree.HasUpdate)
            {
                btnUpdate.Text = "v" + ownerTree.LatestVersion + " 업데이트";
                btnUpdate.BackColor = ColorTranslator.FromHtml("#CFA044");
                btnUpdate.ForeColor = ColorTranslator.FromHtml("#0B1019");
                lblHint.Text = "새 버전(v" + ownerTree.LatestVersion + ")이 있습니다! 버튼을 눌러 업데이트하세요.";
            }
            else
            {
                btnUpdate.Text = "업데이트 확인";
                btnUpdate.BackColor = ColorTranslator.FromHtml("#141C2A");
                btnUpdate.ForeColor = ColorTranslator.FromHtml("#ECC770");
                lblHint.Text = "팁: 드래그 이동 · 휠 크기 조절 · 현재 v" + TreeWidgetForm.APP_VERSION;
            }
            btnUpdate.Invalidate();
        }

        public void UpdateSizeReadoutOnly(float scale)
        {
            int pct = (int)Math.Round(scale * 100f);
            sldSize.SetValueSilent(pct);
            lblSizeVal.Text = pct.ToString() + "%";
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            Graphics g = e.Graphics;
            // 외곽 미세 테두리 + 우측 골드 포인트 라인
            using (Pen border = new Pen(ColorTranslator.FromHtml("#243044"), 1f))
                g.DrawRectangle(border, 0, 0, this.Width - 1, this.Height - 1);
            using (Pen goldRight = new Pen(ColorTranslator.FromHtml("#8B6D34"), 2f))
                g.DrawLine(goldRight, this.Width - 1, 1, this.Width - 1, this.Height - 2);
            // 섹션 구분선
            using (Pen div = new Pen(ColorTranslator.FromHtml("#192233"), 1f))
            {
                g.DrawLine(div, 20, 176, this.Width - 20, 176);
                g.DrawLine(div, 20, 420, this.Width - 20, 420);
            }
        }
    }

    public class TreeWidgetForm : Form
    {
        public const string APP_VERSION = "2.1.0";
        private const string UPDATE_MANIFEST_URL = "https://raw.githubusercontent.com/kkukku00/desktop-widget/main/version.json";
        private const string DEFAULT_DOWNLOAD_URL = "https://raw.githubusercontent.com/kkukku00/desktop-widget/main/DesktopTree_v2_Installer.bat";

        private const int BASE_W = 320;
        private const int BASE_H = 370;
        private const float MASTER_SCALE = 2.0f;

        private const int WS_EX_LAYERED = 0x80000;
        private const byte AC_SRC_OVER = 0x00;
        private const byte AC_SRC_ALPHA = 0x01;
        private const int ULW_ALPHA = 0x02;

        [StructLayout(LayoutKind.Sequential)]
        private struct POINT { public int x; public int y; }

        [StructLayout(LayoutKind.Sequential)]
        private struct SIZE { public int cx; public int cy; }

        [StructLayout(LayoutKind.Sequential, Pack = 1)]
        private struct BLENDFUNCTION
        {
            public byte BlendOp;
            public byte BlendFlags;
            public byte SourceConstantAlpha;
            public byte AlphaFormat;
        }

        [DllImport("user32.dll", ExactSpelling = true, SetLastError = true)]
        private static extern bool UpdateLayeredWindow(IntPtr hwnd, IntPtr hdcDst, ref POINT pptDst, ref SIZE psize, IntPtr hdcSrc, ref POINT pprSrc, int crKey, ref BLENDFUNCTION pblend, int dwFlags);

        [DllImport("user32.dll", ExactSpelling = true, SetLastError = true)]
        private static extern IntPtr GetDC(IntPtr hWnd);

        [DllImport("user32.dll", ExactSpelling = true, SetLastError = true)]
        private static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);

        [DllImport("gdi32.dll", ExactSpelling = true, SetLastError = true)]
        private static extern IntPtr CreateCompatibleDC(IntPtr hDC);

        [DllImport("gdi32.dll", ExactSpelling = true, SetLastError = true)]
        private static extern bool DeleteDC(IntPtr hdc);

        [DllImport("gdi32.dll", ExactSpelling = true, SetLastError = true)]
        private static extern IntPtr SelectObject(IntPtr hDC, IntPtr hObject);

        [DllImport("gdi32.dll", ExactSpelling = true, SetLastError = true)]
        private static extern bool DeleteObject(IntPtr hObject);

        private readonly Random random = new Random();
        private readonly Timer animTimer = new Timer();
        private readonly System.Diagnostics.Stopwatch frameWatch = new System.Diagnostics.Stopwatch();

        private readonly Dictionary<string, OrnamentTheme> themes = new Dictionary<string, OrnamentTheme>();
        private SettingsForm settingsForm;

        // 설정 상태
        private string currentObjectType = "tree";
        private string currentThemeKey = "default";
        private string currentLightStyle = "warm";
        private string currentEffectStyle = "snow";
        private bool snowEnabled = true;
        private bool treeSnowEnabled = true;
        private bool rotateEnabled = true;
        private bool initTopMost = true;
        private bool wheelResizeEnabled = true;
        private bool lanternEnabled = true;
        private float currentScale = 1.0f;
        private float targetScale = 1.0f;
        private float lightBrightness = 1.0f;
        private float snowAmount = 0.70f;
        private float treeSnowLevel = 0.65f;
        private float rotateSpeed = 0.50f;
        private float animSpeed = 1.0f;
        private double rotAngle = 0.0;
        private double wheelAngle = 0.0;

        // 부드러운 휠 크기 보간용 앵커 및 저장 디바운스
        private double anchorCenterX = 0;
        private double anchorBottomY = 0;
        private bool hasAnchor = false;
        private int saveDelayTicks = 0;

        private bool hasUpdate = false;
        private bool isUpdating = false;
        private string latestVersion = APP_VERSION;
        private string latestDownloadUrl = DEFAULT_DOWNLOAD_URL;
        private string latestNotes = "";

        public bool HasUpdate { get { return hasUpdate; } }
        public bool IsUpdating { get { return isUpdating; } }
        public string LatestVersion { get { return latestVersion; } }

        public string CurrentObjectType { get { return currentObjectType; } }
        public string CurrentThemeKey { get { return currentThemeKey; } }
        public string CurrentLightStyle { get { return currentLightStyle; } }
        public string CurrentEffectStyle { get { return currentEffectStyle; } }
        public bool SnowEnabled { get { return snowEnabled; } }
        public bool TreeSnowEnabled { get { return treeSnowEnabled; } }
        public bool RotateEnabled { get { return rotateEnabled; } }
        public bool WheelResizeEnabled { get { return wheelResizeEnabled; } }
        public bool LanternEnabled { get { return lanternEnabled; } }
        public float TargetScale { get { return targetScale; } }
        public float LightBrightness { get { return lightBrightness; } }
        public float SnowAmount { get { return snowAmount; } }
        public float TreeSnowLevel { get { return treeSnowLevel; } }
        public float RotateSpeed { get { return rotateSpeed; } }
        public float AnimSpeed { get { return animSpeed; } }

        private readonly string legacyThemeFilePath;
        private readonly string settingsFilePath;

        private int curW = BASE_W;
        private int curH = BASE_H;
        // 2배 고해상도 캐시: 배경(바닥+화분+실사 전나무) + 앞쪽 소품(선물상자+랜턴)
        private Bitmap masterStaticTreeLayer;
        private Bitmap masterFrontPropsLayer;
        private Bitmap frameBuffer;
        private double animPhase = 0;

        private readonly Snowflake[] snowflakes = new Snowflake[64];

        private readonly Color[] multiHaloColors = new Color[]
        {
            Color.FromArgb(255, 75, 90),
            Color.FromArgb(255, 210, 85),
            Color.FromArgb(60, 224, 125),
            Color.FromArgb(80, 170, 255),
            Color.FromArgb(220, 110, 255)
        };

        private readonly PointF[] fairyLights = new PointF[]
        {
            new PointF(156, 52), new PointF(168, 62), new PointF(146, 76), new PointF(175, 80),
            new PointF(158, 94), new PointF(136, 102), new PointF(182, 104), new PointF(162, 118),
            new PointF(128, 126), new PointF(192, 128), new PointF(148, 140), new PointF(172, 142),
            new PointF(118, 152), new PointF(202, 154), new PointF(140, 162), new PointF(164, 166),
            new PointF(184, 172), new PointF(110, 182), new PointF(210, 184), new PointF(132, 192),
            new PointF(156, 196), new PointF(180, 198), new PointF(102, 212), new PointF(218, 214),
            new PointF(126, 222), new PointF(150, 224), new PointF(174, 226), new PointF(198, 230),
            new PointF(94, 242),  new PointF(226, 244), new PointF(116, 250), new PointF(142, 254),
            new PointF(168, 256), new PointF(194, 258), new PointF(86, 272),  new PointF(234, 274),
            new PointF(108, 280), new PointF(136, 284), new PointF(162, 286), new PointF(188, 284),
            new PointF(214, 288), new PointF(98, 298),  new PointF(152, 300), new PointF(200, 300),
            new PointF(124, 302), new PointF(176, 302), new PointF(160, 132), new PointF(146, 178),
            new PointF(188, 212), new PointF(114, 232), new PointF(204, 266), new PointF(130, 268)
        };
        private readonly double[] lightPhases;
        private readonly double[] lightSpeeds;

        private readonly BaubleSpec[] baubles = new BaubleSpec[]
        {
            new BaubleSpec(150, 54, 5.5f, false, false),
            new BaubleSpec(166, 58, 6.5f, true, false),
            new BaubleSpec(138, 76, 5.5f, false, false),
            new BaubleSpec(158, 82, 6.5f, false, false),
            new BaubleSpec(178, 86, 5.5f, false, false),
            new BaubleSpec(132, 100, 7.5f, false, false),
            new BaubleSpec(182, 108, 6.8f, true, true),
            new BaubleSpec(142, 118, 5.8f, true, false),
            new BaubleSpec(196, 114, 5.5f, false, false),
            new BaubleSpec(122, 138, 6.8f, false, false),
            new BaubleSpec(144, 146, 7.5f, false, false),
            new BaubleSpec(178, 146, 8.8f, false, false),
            new BaubleSpec(200, 156, 7.6f, true, true),
            new BaubleSpec(158, 166, 7.8f, true, false),
            new BaubleSpec(110, 172, 5.8f, false, false),
            new BaubleSpec(178, 184, 8.0f, false, false),
            new BaubleSpec(198, 182, 5.8f, false, false),
            new BaubleSpec(136, 198, 8.8f, true, false),
            new BaubleSpec(110, 206, 7.5f, false, false),
            new BaubleSpec(168, 204, 5.8f, false, false),
            new BaubleSpec(190, 212, 8.8f, true, true),
            new BaubleSpec(212, 204, 5.8f, false, false),
            new BaubleSpec(122, 230, 8.8f, true, false),
            new BaubleSpec(168, 232, 9.0f, false, false),
            new BaubleSpec(210, 234, 9.2f, true, false),
            new BaubleSpec(96, 244, 6.0f, false, false),
            new BaubleSpec(146, 256, 5.8f, false, false),
            new BaubleSpec(170, 258, 8.8f, true, true),
            new BaubleSpec(212, 260, 7.6f, false, false),
            new BaubleSpec(98, 272, 7.6f, false, false),
            new BaubleSpec(128, 278, 6.8f, false, false),
            new BaubleSpec(158, 282, 9.0f, true, false),
            new BaubleSpec(216, 284, 7.8f, false, false),
            new BaubleSpec(86, 294, 7.8f, true, false),
            new BaubleSpec(114, 298, 6.8f, false, false),
            new BaubleSpec(164, 304, 9.2f, true, true),
            new BaubleSpec(194, 304, 8.8f, false, false),
            new BaubleSpec(230, 296, 7.8f, true, false)
        };

        private readonly PointF[] bowPositions = new PointF[]
        {
            new PointF(178, 70),
            new PointF(160, 106),
            new PointF(134, 176),
            new PointF(218, 224),
            new PointF(132, 248),
            new PointF(198, 262),
            new PointF(136, 290)
        };

        private readonly float[][] icicles = new float[][]
        {
            new float[] { 144, 68, 22 },
            new float[] { 188, 96, 26 },
            new float[] { 128, 118, 24 },
            new float[] { 166, 126, 28 },
            new float[] { 206, 138, 26 },
            new float[] { 116, 184, 28 },
            new float[] { 150, 202, 30 },
            new float[] { 194, 232, 32 },
            new float[] { 102, 250, 28 },
            new float[] { 224, 258, 30 }
        };

        private bool isDragging = false;
        private Point dragStartPoint;

        protected override CreateParams CreateParams
        {
            get
            {
                CreateParams cp = base.CreateParams;
                cp.ExStyle |= WS_EX_LAYERED;
                return cp;
            }
        }

        public TreeWidgetForm()
        {
            string appDataDir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "DesktopTreeWidget"
            );
            legacyThemeFilePath = Path.Combine(appDataDir, "theme.txt");
            settingsFilePath = Path.Combine(appDataDir, "settings.txt");

            InitThemes();
            LoadSettings();
            targetScale = currentScale;
            InitSnowflakes();

            curW = (int)Math.Round(BASE_W * currentScale);
            curH = (int)Math.Round(BASE_H * currentScale);

            this.Text = "Desktop Tree Widget";
            this.FormBorderStyle = FormBorderStyle.None;
            this.ShowInTaskbar = false;
            this.ClientSize = new Size(curW, curH);
            this.StartPosition = FormStartPosition.Manual;

            Rectangle wa = Screen.PrimaryScreen.WorkingArea;
            this.Location = new Point(wa.Right - curW - 20, wa.Bottom - curH - 8);
            SyncAnchor();

            lightPhases = new double[fairyLights.Length];
            lightSpeeds = new double[fairyLights.Length];
            for (int i = 0; i < fairyLights.Length; i++)
            {
                lightPhases[i] = random.NextDouble() * Math.PI * 2.0;
                lightSpeeds[i] = 0.06 + random.NextDouble() * 0.09;
            }

            frameBuffer = new Bitmap(curW, curH, PixelFormat.Format32bppArgb);
            BuildContextMenu();

            this.MouseDown += OnWidgetMouseDown;
            this.MouseMove += OnWidgetMouseMove;
            this.MouseUp += OnWidgetMouseUp;
            this.MouseWheel += OnWidgetMouseWheel;
            this.MouseDoubleClick += (s, e) => { if (e.Button == MouseButtons.Left) OpenSettingsWindow(); };

            RebuildMasterStaticLayer();
            RenderFrame();

            // 16ms (~60fps) Stopwatch 실경과 시간 기반 초부드러운 회전 + 스프링 보간 루프
            frameWatch.Start();
            animTimer.Interval = 16;
            animTimer.Tick += OnAnimTick;
            animTimer.Start();

            // 시작 시 백그라운드로 조용히 최신 버전 확인 (오프라인 시 무시)
            CheckForUpdatesAsync(false);
        }

        private static string ExtractJsonField(string json, string key)
        {
            System.Text.RegularExpressions.Match m = System.Text.RegularExpressions.Regex.Match(
                json, "\"" + key + "\"\\s*:\\s*\"([^\"]*)\"");
            return m.Success ? m.Groups[1].Value : "";
        }

        private static bool IsNewerVersion(string remoteVer, string localVer)
        {
            try
            {
                Version rv = new Version(remoteVer);
                Version lv = new Version(localVer);
                return rv > lv;
            }
            catch { return false; }
        }

        public void CheckForUpdatesAsync(bool manual)
        {
            System.Threading.ThreadPool.QueueUserWorkItem(delegate
            {
                try
                {
                    System.Net.ServicePointManager.SecurityProtocol = (System.Net.SecurityProtocolType)3072 | (System.Net.SecurityProtocolType)768;
                    using (System.Net.WebClient wc = new System.Net.WebClient())
                    {
                        wc.Encoding = System.Text.Encoding.UTF8;
                        wc.Headers.Add("User-Agent", "DesktopTreeWidgetV2/" + APP_VERSION);
                        string url = UPDATE_MANIFEST_URL + "?t=" + DateTime.UtcNow.Ticks.ToString();
                        string json = wc.DownloadString(url);
                        string rVer = ExtractJsonField(json, "version");
                        string rUrl = ExtractJsonField(json, "downloadUrl");
                        string rNotes = ExtractJsonField(json, "notes");
                        if (string.IsNullOrEmpty(rUrl)) rUrl = DEFAULT_DOWNLOAD_URL;

                        bool newer = !string.IsNullOrEmpty(rVer) && IsNewerVersion(rVer, APP_VERSION);
                        this.BeginInvoke((MethodInvoker)delegate
                        {
                            if (newer)
                            {
                                hasUpdate = true;
                                latestVersion = rVer;
                                latestDownloadUrl = rUrl;
                                latestNotes = rNotes;
                            }
                            else
                            {
                                hasUpdate = false;
                            }
                            if (settingsForm != null && !settingsForm.IsDisposed) settingsForm.UpdateVersionUI();
                            if (manual)
                            {
                                if (newer)
                                {
                                    string msg = "새 버전(v" + rVer + ")이 출시되었습니다!" +
                                        (string.IsNullOrEmpty(rNotes) ? "" : "\n\n변경 내용: " + rNotes) +
                                        "\n\n지금 바로 업데이트할까요? (기존 설정은 유지됩니다)";
                                    DialogResult dr = MessageBox.Show(msg, "업데이트 가능", MessageBoxButtons.YesNo, MessageBoxIcon.Information);
                                    if (dr == DialogResult.Yes) StartSelfUpdate();
                                }
                                else
                                {
                                    MessageBox.Show("현재 최신 버전(v" + APP_VERSION + ")을 사용 중입니다.", "업데이트 확인", MessageBoxButtons.OK, MessageBoxIcon.Information);
                                }
                            }
                        });
                    }
                }
                catch
                {
                    if (manual)
                    {
                        this.BeginInvoke((MethodInvoker)delegate
                        {
                            if (settingsForm != null && !settingsForm.IsDisposed) settingsForm.UpdateVersionUI();
                            MessageBox.Show("업데이트 서버에 연결할 수 없습니다.\n인터넷 연결 또는 GitHub 저장소(version.json)를 확인해 주세요.", "업데이트 확인 실패", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                        });
                    }
                }
            });
        }

        public void StartSelfUpdate()
        {
            if (isUpdating) return;
            isUpdating = true;
            if (settingsForm != null && !settingsForm.IsDisposed) settingsForm.UpdateVersionUI();

            string dlUrl = string.IsNullOrEmpty(latestDownloadUrl) ? DEFAULT_DOWNLOAD_URL : latestDownloadUrl;
            System.Threading.ThreadPool.QueueUserWorkItem(delegate
            {
                try
                {
                    System.Net.ServicePointManager.SecurityProtocol = (System.Net.SecurityProtocolType)3072 | (System.Net.SecurityProtocolType)768;
                    string tmpBat = Path.Combine(Path.GetTempPath(), "DesktopTree_v2_Update.bat");
                    using (System.Net.WebClient wc = new System.Net.WebClient())
                    {
                        wc.Headers.Add("User-Agent", "DesktopTreeWidgetV2/" + APP_VERSION);
                        wc.DownloadFile(dlUrl + "?t=" + DateTime.UtcNow.Ticks.ToString(), tmpBat);
                    }
                    System.Diagnostics.ProcessStartInfo psi = new System.Diagnostics.ProcessStartInfo();
                    psi.FileName = "cmd.exe";
                    psi.Arguments = "/c set DESKTOP_WIDGET_AUTOUPDATE=1 && \"" + tmpBat + "\"";
                    psi.WindowStyle = System.Diagnostics.ProcessWindowStyle.Hidden;
                    psi.CreateNoWindow = true;
                    psi.UseShellExecute = false;
                    System.Diagnostics.Process.Start(psi);

                    this.BeginInvoke((MethodInvoker)delegate { Application.Exit(); });
                }
                catch (Exception ex)
                {
                    this.BeginInvoke((MethodInvoker)delegate
                    {
                        isUpdating = false;
                        if (settingsForm != null && !settingsForm.IsDisposed) settingsForm.UpdateVersionUI();
                        MessageBox.Show("업데이트 다운로드 중 오류가 발생했습니다:\n" + ex.Message, "업데이트 오류", MessageBoxButtons.OK, MessageBoxIcon.Error);
                    });
                }
            });
        }

        private void OnAnimTick(object sender, EventArgs e)
        {
            double dt = Math.Min(0.05, Math.Max(0.004, frameWatch.Elapsed.TotalSeconds));
            frameWatch.Restart();

            animPhase += dt * 1.80 * animSpeed;
            if (rotateEnabled && rotateSpeed > 0.001f)
            {
                if (currentObjectType == "ferris")
                {
                    wheelAngle += dt * rotateSpeed * 0.42;
                    if (wheelAngle > Math.PI * 2.0) wheelAngle -= Math.PI * 2.0;
                }
                else
                {
                    rotAngle += dt * rotateSpeed * 0.75;
                    if (rotAngle > Math.PI * 2.0) rotAngle -= Math.PI * 2.0;
                }
            }
            if (snowEnabled) UpdateSnowflakes();

            // 부드러운 지수 보간으로 휠/슬라이더 크기 변경
            float diff = targetScale - currentScale;
            if (Math.Abs(diff) > 0.0012f)
            {
                currentScale += diff * (float)(1.0 - Math.Pow(0.0004, dt));
                ApplyCurrentScaleGeometry();
            }
            else if (Math.Abs(diff) > 0.00001f)
            {
                currentScale = targetScale;
                ApplyCurrentScaleGeometry();
            }

            if (saveDelayTicks > 0)
            {
                saveDelayTicks--;
                if (saveDelayTicks == 0) SaveSettings();
            }

            RenderFrame();
        }

        private void SyncAnchor()
        {
            anchorCenterX = this.Left + curW * 0.5;
            anchorBottomY = this.Top + curH;
            hasAnchor = true;
        }

        private void ApplyCurrentScaleGeometry()
        {
            if (!hasAnchor) SyncAnchor();
            int newW = Math.Max(64, (int)Math.Round(BASE_W * currentScale));
            int newH = Math.Max(74, (int)Math.Round(BASE_H * currentScale));
            int newLeft = (int)Math.Round(anchorCenterX - newW * 0.5);
            int newTop = (int)Math.Round(anchorBottomY - newH);

            if (newW != curW || newH != curH)
            {
                curW = newW;
                curH = newH;
                if (frameBuffer != null) frameBuffer.Dispose();
                frameBuffer = new Bitmap(curW, curH, PixelFormat.Format32bppArgb);
            }

            this.SetBounds(newLeft, newTop, curW, curH);
        }

        private void ScheduleSave()
        {
            saveDelayTicks = 16; // ~400ms 디바운스 후 저장
        }

        private void InitThemes()
        {
            themes["default"] = new OrnamentTheme
            {
                Key = "default", DisplayName = "기본 (레드 & 골드)",
                PrimaryMain = ColorTranslator.FromHtml("#B81118"),
                PrimaryDark = ColorTranslator.FromHtml("#4A0306"),
                PrimaryLight = ColorTranslator.FromHtml("#FF5E62"),
                SecondaryMain = ColorTranslator.FromHtml("#CFA049"),
                SecondaryDark = ColorTranslator.FromHtml("#5C3C08"),
                SecondaryLight = ColorTranslator.FromHtml("#FFF1BE"),
                BowDark = ColorTranslator.FromHtml("#3A0308"),
                BowMain = ColorTranslator.FromHtml("#7D0B14"),
                BowHighlight = ColorTranslator.FromHtml("#B82532"),
                IcicleColor = ColorTranslator.FromHtml("#F5E2B8"),
                GiftRibbonColor = ColorTranslator.FromHtml("#7A0D16")
            };
            themes["gold"] = new OrnamentTheme
            {
                Key = "gold", DisplayName = "금색 (로열 골드)",
                PrimaryMain = ColorTranslator.FromHtml("#CFA034"),
                PrimaryDark = ColorTranslator.FromHtml("#5E3E05"),
                PrimaryLight = ColorTranslator.FromHtml("#FFF4C2"),
                SecondaryMain = ColorTranslator.FromHtml("#E6C67A"),
                SecondaryDark = ColorTranslator.FromHtml("#785513"),
                SecondaryLight = ColorTranslator.FromHtml("#FFFFFF"),
                BowDark = ColorTranslator.FromHtml("#5E3D07"),
                BowMain = ColorTranslator.FromHtml("#B38222"),
                BowHighlight = ColorTranslator.FromHtml("#E6C060"),
                IcicleColor = ColorTranslator.FromHtml("#FFF0B8"),
                GiftRibbonColor = ColorTranslator.FromHtml("#A67A22")
            };
            themes["white"] = new OrnamentTheme
            {
                Key = "white", DisplayName = "흰색 (스노우 화이트)",
                PrimaryMain = ColorTranslator.FromHtml("#E8EEF5"),
                PrimaryDark = ColorTranslator.FromHtml("#64748B"),
                PrimaryLight = ColorTranslator.FromHtml("#FFFFFF"),
                SecondaryMain = ColorTranslator.FromHtml("#CBD5E1"),
                SecondaryDark = ColorTranslator.FromHtml("#475569"),
                SecondaryLight = ColorTranslator.FromHtml("#FFFFFF"),
                BowDark = ColorTranslator.FromHtml("#64748B"),
                BowMain = ColorTranslator.FromHtml("#CBD5E1"),
                BowHighlight = ColorTranslator.FromHtml("#FFFFFF"),
                IcicleColor = ColorTranslator.FromHtml("#F0F9FF"),
                GiftRibbonColor = ColorTranslator.FromHtml("#B8C4D4")
            };
            themes["purple"] = new OrnamentTheme
            {
                Key = "purple", DisplayName = "보라색 (로열 퍼플)",
                PrimaryMain = ColorTranslator.FromHtml("#7E22B8"),
                PrimaryDark = ColorTranslator.FromHtml("#31084F"),
                PrimaryLight = ColorTranslator.FromHtml("#DFADFF"),
                SecondaryMain = ColorTranslator.FromHtml("#B574F0"),
                SecondaryDark = ColorTranslator.FromHtml("#4C157A"),
                SecondaryLight = ColorTranslator.FromHtml("#F3DEFF"),
                BowDark = ColorTranslator.FromHtml("#2B0745"),
                BowMain = ColorTranslator.FromHtml("#5F158C"),
                BowHighlight = ColorTranslator.FromHtml("#9E47D4"),
                IcicleColor = ColorTranslator.FromHtml("#EFE0FF"),
                GiftRibbonColor = ColorTranslator.FromHtml("#5F158C")
            };
            themes["blue"] = new OrnamentTheme
            {
                Key = "blue", DisplayName = "파란색 (윈터 블루)",
                PrimaryMain = ColorTranslator.FromHtml("#184BB5"),
                PrimaryDark = ColorTranslator.FromHtml("#0A1D4D"),
                PrimaryLight = ColorTranslator.FromHtml("#8CC0FF"),
                SecondaryMain = ColorTranslator.FromHtml("#5596EB"),
                SecondaryDark = ColorTranslator.FromHtml("#16327D"),
                SecondaryLight = ColorTranslator.FromHtml("#E0F2FE"),
                BowDark = ColorTranslator.FromHtml("#0B1B42"),
                BowMain = ColorTranslator.FromHtml("#1842A8"),
                BowHighlight = ColorTranslator.FromHtml("#4B7CF0"),
                IcicleColor = ColorTranslator.FromHtml("#E0F2FE"),
                GiftRibbonColor = ColorTranslator.FromHtml("#1842A8")
            };
        }

        private void InitSnowflakes()
        {
            for (int i = 0; i < snowflakes.Length; i++)
            {
                snowflakes[i] = new Snowflake
                {
                    X = (float)(16 + random.NextDouble() * (BASE_W - 32)),
                    Y = (float)(random.NextDouble() * (BASE_H - 20)),
                    R = (float)(1.1 + random.NextDouble() * 2.1),
                    SpeedY = (float)(0.36 + random.NextDouble() * 0.62),
                    SwayAmp = (float)(5.0 + random.NextDouble() * 11.0),
                    SwayFreq = (float)(0.40 + random.NextDouble() * 0.55),
                    Phase = (float)(random.NextDouble() * Math.PI * 2.0),
                    Alpha = (float)(0.45 + random.NextDouble() * 0.50)
                };
            }
        }

        private void UpdateSnowflakes()
        {
            for (int i = 0; i < snowflakes.Length; i++)
            {
                if (currentEffectStyle == "bubble")
                {
                    // 비누방울은 아래에서 위로 부드럽게 떠오름
                    snowflakes[i].Y -= snowflakes[i].SpeedY * 0.78f;
                    if (snowflakes[i].Y < 10f)
                    {
                        snowflakes[i].Y = BASE_H - 12f;
                        snowflakes[i].X = (float)(20 + random.NextDouble() * (BASE_W - 40));
                    }
                }
                else if (currentEffectStyle == "cherry")
                {
                    // 벚꽃 잎은 산들바람을 타고 대각선으로 흩날림
                    snowflakes[i].Y += snowflakes[i].SpeedY * 0.90f;
                    snowflakes[i].X += 0.24f;
                    if (snowflakes[i].Y > BASE_H - 12f || snowflakes[i].X > BASE_W - 10f)
                    {
                        if (random.NextDouble() < 0.72)
                        {
                            snowflakes[i].Y = 4f;
                            snowflakes[i].X = (float)(12 + random.NextDouble() * (BASE_W - 36));
                        }
                        else
                        {
                            snowflakes[i].X = 12f;
                            snowflakes[i].Y = (float)(16 + random.NextDouble() * (BASE_H * 0.65f));
                        }
                    }
                }
                else if (currentEffectStyle == "meteor")
                {
                    // 유성우: 오른쪽 위에서 왼쪽 아래로 시원하게 떨어지는 별똥별
                    float sp = 2.6f + snowflakes[i].SpeedY * 2.8f;
                    snowflakes[i].X -= sp * 1.18f;
                    snowflakes[i].Y += sp * 0.82f;
                    if (snowflakes[i].Y > BASE_H + 30f || snowflakes[i].X < -45f)
                    {
                        if (random.NextDouble() < 0.65)
                        {
                            snowflakes[i].X = (float)(80 + random.NextDouble() * (BASE_W + 90));
                            snowflakes[i].Y = (float)(-20 - random.NextDouble() * 110);
                        }
                        else
                        {
                            snowflakes[i].X = (float)(BASE_W + 15 + random.NextDouble() * 90);
                            snowflakes[i].Y = (float)(random.NextDouble() * (BASE_H * 0.55));
                        }
                    }
                }
                else
                {
                    snowflakes[i].Y += snowflakes[i].SpeedY;
                    if (snowflakes[i].Y > BASE_H - 12f)
                    {
                        snowflakes[i].Y = 4f;
                        snowflakes[i].X = (float)(16 + random.NextDouble() * (BASE_W - 32));
                    }
                }
            }
        }

        private void LoadSettings()
        {
            this.TopMost = initTopMost;
            try
            {
                if (File.Exists(settingsFilePath))
                {
                    string[] lines = File.ReadAllLines(settingsFilePath);
                    foreach (string line in lines)
                    {
                        int eq = line.IndexOf('=');
                        if (eq <= 0) continue;
                        string k = line.Substring(0, eq).Trim();
                        string v = line.Substring(eq + 1).Trim();
                        bool b; float f;
                        if (k == "object" && (v == "tree" || v == "ferris")) currentObjectType = v;
                        else if (k == "theme" && themes.ContainsKey(v)) currentThemeKey = v;
                        else if (k == "light" && IsValidLightStyle(v)) currentLightStyle = v;
                        else if (k == "effect" && (v == "snow" || v == "cherry" || v == "bubble" || v == "meteor")) currentEffectStyle = v;
                        else if (k == "snow" && bool.TryParse(v, out b)) snowEnabled = b;
                        else if (k == "treeSnow" && bool.TryParse(v, out b)) treeSnowEnabled = b;
                        else if (k == "rotate" && bool.TryParse(v, out b)) rotateEnabled = b;
                        else if (k == "topMost" && bool.TryParse(v, out b)) this.TopMost = b;
                        else if (k == "wheelResize" && bool.TryParse(v, out b)) wheelResizeEnabled = b;
                        else if (k == "lantern" && bool.TryParse(v, out b)) lanternEnabled = b;
                        else if (k == "scale" && float.TryParse(v, NumberStyles.Float, CultureInfo.InvariantCulture, out f)) currentScale = ClampScale(f);
                        else if (k == "brightness" && float.TryParse(v, NumberStyles.Float, CultureInfo.InvariantCulture, out f)) lightBrightness = Math.Max(0.30f, Math.Min(1.50f, f));
                        else if (k == "snowAmount" && float.TryParse(v, NumberStyles.Float, CultureInfo.InvariantCulture, out f)) snowAmount = Math.Max(0.10f, Math.Min(1.00f, f));
                        else if (k == "treeSnowLevel" && float.TryParse(v, NumberStyles.Float, CultureInfo.InvariantCulture, out f)) treeSnowLevel = Math.Max(0.0f, Math.Min(1.00f, f));
                        else if (k == "rotSpeed" && float.TryParse(v, NumberStyles.Float, CultureInfo.InvariantCulture, out f)) rotateSpeed = Math.Max(0.0f, Math.Min(2.00f, f));
                        else if (k == "animSpeed" && float.TryParse(v, NumberStyles.Float, CultureInfo.InvariantCulture, out f)) animSpeed = Math.Max(0.40f, Math.Min(1.80f, f));
                    }
                }
                else if (File.Exists(legacyThemeFilePath))
                {
                    string saved = File.ReadAllText(legacyThemeFilePath).Trim();
                    if (themes.ContainsKey(saved)) currentThemeKey = saved;
                }
            }
            catch { }
        }

        private void SaveSettings()
        {
            try
            {
                string dir = Path.GetDirectoryName(settingsFilePath);
                if (!Directory.Exists(dir)) Directory.CreateDirectory(dir);
                string content =
                    "object=" + currentObjectType + Environment.NewLine +
                    "theme=" + currentThemeKey + Environment.NewLine +
                    "light=" + currentLightStyle + Environment.NewLine +
                    "effect=" + currentEffectStyle + Environment.NewLine +
                    "snow=" + snowEnabled.ToString() + Environment.NewLine +
                    "treeSnow=" + treeSnowEnabled.ToString() + Environment.NewLine +
                    "rotate=" + rotateEnabled.ToString() + Environment.NewLine +
                    "topMost=" + this.TopMost.ToString() + Environment.NewLine +
                    "wheelResize=" + wheelResizeEnabled.ToString() + Environment.NewLine +
                    "lantern=" + lanternEnabled.ToString() + Environment.NewLine +
                    "scale=" + targetScale.ToString("0.00", CultureInfo.InvariantCulture) + Environment.NewLine +
                    "brightness=" + lightBrightness.ToString("0.00", CultureInfo.InvariantCulture) + Environment.NewLine +
                    "snowAmount=" + snowAmount.ToString("0.00", CultureInfo.InvariantCulture) + Environment.NewLine +
                    "treeSnowLevel=" + treeSnowLevel.ToString("0.00", CultureInfo.InvariantCulture) + Environment.NewLine +
                    "rotSpeed=" + rotateSpeed.ToString("0.00", CultureInfo.InvariantCulture) + Environment.NewLine +
                    "animSpeed=" + animSpeed.ToString("0.00", CultureInfo.InvariantCulture);
                File.WriteAllText(settingsFilePath, content);
            }
            catch { }
        }

        private bool IsValidLightStyle(string style)
        {
            return style == "warm" || style == "multicolor" || style == "aurora" || style == "candle" || style == "twinkle";
        }

        private float ClampScale(float s)
        {
            if (s < 0.60f) return 0.60f;
            if (s > 1.60f) return 1.60f;
            return s;
        }

        private void BuildContextMenu()
        {
            ContextMenuStrip menu = new ContextMenuStrip();
            menu.Renderer = new DarkMenuRenderer();

            ToolStripMenuItem openSettingsItem = new ToolStripMenuItem("설정 열기... (더블클릭)");
            openSettingsItem.Font = new Font("맑은 고딕", 9f, FontStyle.Bold);
            openSettingsItem.Click += (s, e) => { OpenSettingsWindow(); };

            ToolStripMenuItem objTreeItem = new ToolStripMenuItem("오브젝트: 크리스마스 트리");
            objTreeItem.Click += (s, e) => { SetObjectType("tree"); if (settingsForm != null && settingsForm.Visible) settingsForm.SyncFromTree(); };

            ToolStripMenuItem objFerrisItem = new ToolStripMenuItem("오브젝트: 대관람차");
            objFerrisItem.Click += (s, e) => { SetObjectType("ferris"); if (settingsForm != null && settingsForm.Visible) settingsForm.SyncFromTree(); };

            ToolStripMenuItem resetSizeItem = new ToolStripMenuItem("크기 초기화 (100%)");
            resetSizeItem.Click += (s, e) =>
            {
                SetTargetScaleFromUI(1.0f);
                if (settingsForm != null && settingsForm.Visible) settingsForm.UpdateSizeReadoutOnly(1.0f);
            };

            ToolStripMenuItem exitItem = new ToolStripMenuItem("종료");
            exitItem.Click += (s, e) => { Application.Exit(); };

            menu.Items.Add(openSettingsItem);
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add(objTreeItem);
            menu.Items.Add(objFerrisItem);
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add(resetSizeItem);
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add(exitItem);
            this.ContextMenuStrip = menu;
        }

        public void OpenSettingsWindow()
        {
            if (settingsForm == null || settingsForm.IsDisposed)
            {
                settingsForm = new SettingsForm(this);
            }
            settingsForm.SyncFromTree();
            Rectangle wa = Screen.FromControl(this).WorkingArea;
            int sx = this.Left - settingsForm.Width - 14;
            if (sx < wa.Left + 10) sx = this.Right + 14;
            if (sx + settingsForm.Width > wa.Right - 10) sx = wa.Left + (wa.Width - settingsForm.Width) / 2;
            int sy = this.Bottom - settingsForm.Height;
            if (sy < wa.Top + 10) sy = wa.Top + 10;
            if (sy + settingsForm.Height > wa.Bottom - 10) sy = wa.Bottom - settingsForm.Height - 10;
            settingsForm.Location = new Point(sx, sy);
            settingsForm.Show();
            settingsForm.BringToFront();
        }

        public void SetObjectType(string objType)
        {
            if (objType != "tree" && objType != "ferris") return;
            currentObjectType = objType;
            ScheduleSave();
        }

        public void SetTheme(string key)
        {
            if (!themes.ContainsKey(key)) return;
            currentThemeKey = key;
            RebuildMasterStaticLayer();
            ScheduleSave();
        }

        public void SetLightStyle(string style)
        {
            if (!IsValidLightStyle(style)) return;
            currentLightStyle = style;
            ScheduleSave();
        }

        public void SetEffectStyle(string effect)
        {
            if (effect != "snow" && effect != "cherry" && effect != "bubble" && effect != "meteor") return;
            currentEffectStyle = effect;
            ScheduleSave();
        }

        public void SetBrightness(float b)
        {
            lightBrightness = Math.Max(0.30f, Math.Min(1.50f, b));
            ScheduleSave();
        }

        public void SetSnowAmount(float a)
        {
            snowAmount = Math.Max(0.10f, Math.Min(1.00f, a));
            ScheduleSave();
        }

        public void SetAnimSpeed(float sp)
        {
            animSpeed = Math.Max(0.40f, Math.Min(1.80f, sp));
            ScheduleSave();
        }

        public void SetSnowEnabled(bool on)
        {
            snowEnabled = on;
            ScheduleSave();
        }

        public void SetTreeSnowEnabled(bool on)
        {
            treeSnowEnabled = on;
            RebuildMasterStaticLayer();
            ScheduleSave();
        }

        public void SetTreeSnowLevel(float lvl)
        {
            treeSnowLevel = Math.Max(0.0f, Math.Min(1.0f, lvl));
            if (treeSnowLevel > 0.005f) treeSnowEnabled = true;
            RebuildMasterStaticLayer();
            ScheduleSave();
        }

        public void SetRotateEnabled(bool on)
        {
            rotateEnabled = on;
            ScheduleSave();
        }

        public void SetRotateSpeed(float sp)
        {
            rotateSpeed = Math.Max(0.0f, Math.Min(2.0f, sp));
            if (rotateSpeed > 0.005f) rotateEnabled = true;
            ScheduleSave();
        }

        public void ResetDefaults()
        {
            currentThemeKey = "default";
            currentLightStyle = "warm";
            currentEffectStyle = "snow";
            snowEnabled = true;
            treeSnowEnabled = true;
            treeSnowLevel = 0.65f;
            rotateEnabled = true;
            rotateSpeed = 0.50f;
            rotAngle = 0.0;
            this.TopMost = true;
            wheelResizeEnabled = true;
            lanternEnabled = true;
            lightBrightness = 1.0f;
            snowAmount = 0.70f;
            animSpeed = 1.0f;
            SyncAnchor();
            targetScale = 1.0f;
            RebuildMasterStaticLayer();
            ScheduleSave();
        }

        public void SetTopMostEnabled(bool on)
        {
            this.TopMost = on;
            ScheduleSave();
        }

        public void SetWheelResizeEnabled(bool on)
        {
            wheelResizeEnabled = on;
            ScheduleSave();
        }

        public void SetLanternEnabled(bool on)
        {
            lanternEnabled = on;
            ScheduleSave();
        }

        public void SetTargetScaleFromUI(float s)
        {
            SyncAnchor();
            targetScale = ClampScale(s);
            ScheduleSave();
        }

        private void OnWidgetMouseDown(object sender, MouseEventArgs e)
        {
            this.Focus();
            if (e.Button == MouseButtons.Left)
            {
                isDragging = true;
                dragStartPoint = e.Location;
            }
        }

        private void OnWidgetMouseMove(object sender, MouseEventArgs e)
        {
            if (isDragging)
            {
                this.Location = new Point(
                    this.Left + e.X - dragStartPoint.X,
                    this.Top + e.Y - dragStartPoint.Y
                );
                SyncAnchor();
            }
        }

        private void OnWidgetMouseUp(object sender, MouseEventArgs e)
        {
            if (e.Button == MouseButtons.Left)
            {
                isDragging = false;
                SyncAnchor();
            }
        }

        private void OnWidgetMouseWheel(object sender, MouseEventArgs e)
        {
            if (!wheelResizeEnabled) return;
            if (!hasAnchor) SyncAnchor();
            // 고정밀 휠/트랙패드 대응: 1노치당 5% 부드러운 목표치 이동 + 스프링 보간
            float deltaStep = (e.Delta / 120.0f) * 0.05f;
            targetScale = ClampScale(targetScale + deltaStep);
            if (settingsForm != null && !settingsForm.IsDisposed && settingsForm.Visible)
            {
                settingsForm.UpdateSizeReadoutOnly(targetScale);
            }
            ScheduleSave();
        }

        // 2.0x 고해상도 마스터 정적 레이어 생성 (고정 화분·기둥 / 회전 가지 스프라이트 / 앞쪽 소품)
        private void RebuildMasterStaticLayer()
        {
            int mw = (int)(BASE_W * MASTER_SCALE);
            int mh = (int)(BASE_H * MASTER_SCALE);
            float effSnow = treeSnowEnabled ? treeSnowLevel : 0f;

            // 1. 고정 바닥 그림자 + 라탄 화분 + 나무 기둥 (1회만 생성, 회전하지 않음)
            if (masterStaticTreeLayer == null)
            {
                masterStaticTreeLayer = new Bitmap(mw, mh, PixelFormat.Format32bppArgb);
                using (Graphics g = Graphics.FromImage(masterStaticTreeLayer))
                {
                    g.SmoothingMode = SmoothingMode.AntiAlias;
                    g.CompositingQuality = CompositingQuality.HighQuality;
                    g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                    g.Clear(Color.Transparent);
                    g.ScaleTransform(MASTER_SCALE, MASTER_SCALE);
                    DrawFloorShadow(g);
                    DrawWickerBasket(g);
                    DrawFixedTrunk(g);
                }
            }

            // 2. 회전용 3D 솔잎 가지 스프라이트 갱신 (눈 쌓임 정도 변경 시에만 재생성)
            if (sideBoughSprites == null || Math.Abs(cachedSpriteSnow - effSnow) > 0.005f)
            {
                RebuildBoughSprites(effSnow);
            }

            // 3. 앞쪽 고정 소품 (선물 상자 + 캔들 랜턴 + 소품 눈)
            if (masterFrontPropsLayer != null) masterFrontPropsLayer.Dispose();
            masterFrontPropsLayer = new Bitmap(mw, mh, PixelFormat.Format32bppArgb);
            OrnamentTheme theme = themes[currentThemeKey];
            using (Graphics g = Graphics.FromImage(masterFrontPropsLayer))
            {
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.CompositingQuality = CompositingQuality.HighQuality;
                g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.Clear(Color.Transparent);
                g.ScaleTransform(MASTER_SCALE, MASTER_SCALE);
                DrawGiftBoxes(g, theme.GiftRibbonColor);
                DrawCandleLantern(g, 38, 286, 26, 46);
                DrawCandleLantern(g, 256, 288, 26, 44);
                if (effSnow > 0.01f) DrawPropSnowCaps(g, effSnow);
            }
        }

        // 선물 상자 & 캔들 랜턴 지붕 위에 소복이 얹힌 눈 (눈 쌓임 정도 반영)
        private void DrawPropSnowCaps(Graphics g, float lvl)
        {
            float[][] caps = new float[][]
            {
                new float[] { 63, 313, 40, 5.0f },
                new float[] { 87, 324, 30, 4.2f },
                new float[] { 211, 312, 42, 5.2f },
                new float[] { 197, 325, 29, 4.2f },
                new float[] { 37, 289, 28, 4.5f },
                new float[] { 255, 291, 28, 4.5f }
            };
            float hScale = 0.45f + lvl * 0.75f;
            int aShade = (int)(115 * (0.4f + lvl * 0.6f));
            int aSnow = (int)(230 * (0.45f + lvl * 0.55f));
            int aCrest = (int)(245 * (0.45f + lvl * 0.55f));
            using (SolidBrush shade = new SolidBrush(Color.FromArgb(aShade, 165, 198, 232)))
            using (SolidBrush snow = new SolidBrush(Color.FromArgb(aSnow, 246, 251, 255)))
            using (SolidBrush crest = new SolidBrush(Color.FromArgb(aCrest, 255, 255, 255)))
            {
                for (int i = 0; i < caps.Length; i++)
                {
                    float x = caps[i][0], y = caps[i][1], w = caps[i][2], h = caps[i][3] * hScale;
                    g.FillEllipse(shade, x, y + 1.1f, w, h);
                    g.FillEllipse(snow, x + 0.5f, y, w - 1f, h);
                    g.FillEllipse(crest, x + w * 0.14f, y - 0.4f, w * 0.72f, h * 0.65f);
                }
            }
        }

        // 고정 나무 기둥 (라탄 화분 안쪽에서 꼭대기까지 중앙 고정)
        private void DrawFixedTrunk(Graphics g)
        {
            PointF[] trunkPoly = new PointF[]
            {
                new PointF(158.0f, 34f), new PointF(162.0f, 34f),
                new PointF(166.5f, 308f), new PointF(153.5f, 308f)
            };
            using (LinearGradientBrush tb = new LinearGradientBrush(
                new RectangleF(153.5f, 34f, 13f, 274f),
                ColorTranslator.FromHtml("#1A0F07"),
                ColorTranslator.FromHtml("#2A1A0C"),
                LinearGradientMode.Horizontal))
            {
                ColorBlend cb = new ColorBlend();
                cb.Colors = new Color[]
                {
                    ColorTranslator.FromHtml("#1A0F07"),
                    ColorTranslator.FromHtml("#4A2F18"),
                    ColorTranslator.FromHtml("#5B3A1E"),
                    ColorTranslator.FromHtml("#2A1A0C")
                };
                cb.Positions = new float[] { 0f, 0.35f, 0.55f, 1f };
                tb.InterpolationColors = cb;
                g.FillPolygon(tb, trunkPoly);
            }
        }

        private void DrawFloorShadow(Graphics g)
        {
            using (GraphicsPath p = new GraphicsPath())
            {
                p.AddEllipse(24, 326, 272, 32);
                using (PathGradientBrush pgb = new PathGradientBrush(p))
                {
                    pgb.CenterColor = Color.FromArgb(125, 18, 12, 6);
                    pgb.SurroundColors = new Color[] { Color.FromArgb(0, 18, 12, 6) };
                    g.FillEllipse(pgb, 24, 326, 272, 32);
                }
            }
        }

        private void DrawWickerBasket(Graphics g)
        {
            PointF[] basketPoly = new PointF[]
            {
                new PointF(118, 304), new PointF(202, 304),
                new PointF(214, 346), new PointF(106, 346)
            };

            using (GraphicsPath clipPath = new GraphicsPath())
            {
                clipPath.AddPolygon(basketPoly);
                g.SetClip(clipPath);

                using (LinearGradientBrush baseBrush = new LinearGradientBrush(
                    new RectangleF(106, 304, 108, 42),
                    ColorTranslator.FromHtml("#3A1F0D"),
                    ColorTranslator.FromHtml("#8B5A2B"),
                    LinearGradientMode.Horizontal))
                {
                    ColorBlend cb = new ColorBlend();
                    cb.Colors = new Color[]
                    {
                        ColorTranslator.FromHtml("#2F1709"),
                        ColorTranslator.FromHtml("#734520"),
                        ColorTranslator.FromHtml("#996538"),
                        ColorTranslator.FromHtml("#683D1B"),
                        ColorTranslator.FromHtml("#291306")
                    };
                    cb.Positions = new float[] { 0f, 0.25f, 0.48f, 0.78f, 1f };
                    baseBrush.InterpolationColors = cb;
                    g.FillPolygon(baseBrush, basketPoly);
                }

                Random r = new Random(42);
                for (int y = 307; y < 346; y += 4)
                {
                    using (Pen darkRow = new Pen(Color.FromArgb(145, 34, 16, 6), 1.3f))
                    using (Pen hiRow = new Pen(Color.FromArgb(75, 212, 162, 108), 0.9f))
                    {
                        g.DrawLine(darkRow, 104, y, 216, y);
                        g.DrawLine(hiRow, 104, y + 1.4f, 216, y + 1.4f);
                    }
                    for (int x = 108; x < 212; x += 9)
                    {
                        int offset = ((y / 4) % 2 == 0) ? 0 : 4;
                        using (Pen notch = new Pen(Color.FromArgb(95, 28, 12, 4), 1.0f))
                        {
                            g.DrawLine(notch, x + offset, y - 1, x + offset + r.Next(-1, 2), y + 3);
                        }
                    }
                }

                using (LinearGradientBrush topShade = new LinearGradientBrush(
                    new RectangleF(106, 304, 108, 16),
                    Color.FromArgb(185, 10, 6, 2),
                    Color.FromArgb(0, 10, 6, 2),
                    LinearGradientMode.Vertical))
                {
                    g.FillRectangle(topShade, 106, 304, 108, 16);
                }
                g.ResetClip();
            }
        }

        private void DrawGiftBoxes(Graphics g, Color accentRibbon)
        {
            DrawSingleGift(g, 64, 315, 38, 29, ColorTranslator.FromHtml("#D9C3A3"), ColorTranslator.FromHtml("#B89E7A"), ColorTranslator.FromHtml("#9E7238"));
            DrawSingleGift(g, 88, 326, 28, 20, ColorTranslator.FromHtml("#EFE2CF"), ColorTranslator.FromHtml("#CEBCA3"), accentRibbon);
            DrawSingleGift(g, 212, 314, 40, 30, ColorTranslator.FromHtml("#C9AE8A"), ColorTranslator.FromHtml("#A28661"), accentRibbon);
            DrawSingleGift(g, 198, 327, 27, 19, ColorTranslator.FromHtml("#F0E4D2"), ColorTranslator.FromHtml("#D1BEA2"), ColorTranslator.FromHtml("#A67A34"));
        }

        private void DrawSingleGift(Graphics g, float x, float y, float w, float h, Color lightFace, Color darkFace, Color ribbonColor)
        {
            using (SolidBrush sh = new SolidBrush(Color.FromArgb(80, 15, 10, 5)))
                g.FillRectangle(sh, x + 2, y + 3, w, h);

            using (LinearGradientBrush boxGrad = new LinearGradientBrush(new RectangleF(x, y, w, h), lightFace, darkFace, LinearGradientMode.ForwardDiagonal))
                g.FillRectangle(boxGrad, x, y, w, h);

            using (Pen lidShadow = new Pen(Color.FromArgb(70, 40, 25, 10), 1.2f))
                g.DrawLine(lidShadow, x, y + 6, x + w, y + 6);

            float rw = Math.Max(4f, w * 0.16f);
            using (SolidBrush ribBrush = new SolidBrush(ribbonColor))
            {
                g.FillRectangle(ribBrush, x + (w - rw) / 2f, y, rw, h);
                g.FillRectangle(ribBrush, x, y + (h - rw) / 2f, w, rw);
                g.FillEllipse(ribBrush, x + w / 2f - 8, y - 4, 8, 5);
                g.FillEllipse(ribBrush, x + w / 2f, y - 4, 8, 5);
            }
        }

        private void DrawCandleLantern(Graphics g, float x, float y, float w, float h)
        {
            using (LinearGradientBrush glass = new LinearGradientBrush(
                new RectangleF(x + 3, y + 5, w - 6, h - 8),
                Color.FromArgb(65, 255, 200, 110),
                Color.FromArgb(30, 60, 40, 20),
                LinearGradientMode.Vertical))
            {
                g.FillRectangle(glass, x + 3, y + 5, w - 6, h - 8);
            }

            float cw = w * 0.44f;
            float ch = h * 0.56f;
            float cx = x + (w - cw) / 2f;
            float cy = y + h - ch - 4;
            using (LinearGradientBrush candleGrad = new LinearGradientBrush(
                new RectangleF(cx, cy, cw, ch),
                ColorTranslator.FromHtml("#FFF4D6"),
                ColorTranslator.FromHtml("#C9AC7E"),
                LinearGradientMode.Horizontal))
            {
                g.FillRectangle(candleGrad, cx, cy, cw, ch);
            }

            using (Pen framePen = new Pen(ColorTranslator.FromHtml("#4A301A"), 2.0f))
            using (Pen hiFrame = new Pen(Color.FromArgb(110, 165, 118, 72), 0.9f))
            {
                g.DrawRectangle(framePen, x + 2, y + 5, w - 4, h - 7);
                g.DrawLine(framePen, x, y + 5, x + w, y + 5);
                g.DrawLine(framePen, x, y + h - 2, x + w, y + h - 2);
                g.DrawArc(framePen, x + w * 0.25f, y - 4, w * 0.5f, 10, 180, 180);
                g.DrawLine(hiFrame, x + 3, y + 6, x + 3, y + h - 4);
            }
        }

        // ===== 실사 3D 회전 전나무: 사전 렌더링 솔잎 가지 스프라이트 + 실시간 3D 회전 =====
        private class PineBranch
        {
            public float Y0, Dx, Dz, Len, Droop, T;
            public int Pal;
        }

        private struct RotatedBranch
        {
            public PineBranch Br;
            public float Rdx, Rdz;
            public int LightBin;
        }

        private const int NEEDLE_BINS = 24;
        private const int BOUGH_LEVELS = 8;
        private static readonly float[] BOUGH_LIGHTS = new float[] { 0.34f, 0.43f, 0.51f, 0.60f, 0.68f, 0.77f, 0.85f, 0.94f };
        private List<PineBranch> pineBranches;
        private Color[][] needlePalettes;
        private Bitmap[,] sideBoughSprites;
        private Bitmap[,] frontTuftSprites;
        private Bitmap leaderSprite;
        private float cachedSpriteSnow = -1f;

        private static float TreeHalfW(float y)
        {
            return 4f + (float)Math.Pow(Math.Max(0f, (y - 20f) / 276f), 0.95) * 102f;
        }

        private static Color[] BuildNeedleBins(string[] hex, float[] pos)
        {
            Color[] bins = new Color[NEEDLE_BINS];
            for (int i = 0; i < NEEDLE_BINS; i++)
            {
                float t = (i + 0.5f) / NEEDLE_BINS;
                int k = 0;
                while (k < pos.Length - 2 && t > pos[k + 1]) k++;
                float f = Math.Max(0f, Math.Min(1f, (t - pos[k]) / (pos[k + 1] - pos[k])));
                Color a = ColorTranslator.FromHtml(hex[k]);
                Color b = ColorTranslator.FromHtml(hex[k + 1]);
                bins[i] = Color.FromArgb(
                    (int)Math.Round(a.R + (b.R - a.R) * f),
                    (int)Math.Round(a.G + (b.G - a.G) * f),
                    (int)Math.Round(a.B + (b.B - a.B) * f));
            }
            return bins;
        }

        private void EnsurePineBranches()
        {
            if (pineBranches != null) return;
            float[] stopPos = new float[] { 0f, 0.2f, 0.4f, 0.6f, 0.78f, 0.9f, 1f };
            needlePalettes = new Color[][]
            {
                BuildNeedleBins(new string[] { "#030B06", "#0A1F10", "#15361D", "#24522C", "#3B7042", "#5D8B54", "#92B47A" }, stopPos),
                BuildNeedleBins(new string[] { "#030A08", "#0A1E1A", "#14352E", "#225144", "#386D59", "#5A8876", "#95B4A3" }, stopPos)
            };

            pineBranches = new List<PineBranch>();
            Random r = new Random(20261225);
            int tiers = 30;
            for (int i = 0; i < tiers; i++)
            {
                float t = (i + 0.5f) / tiers;
                float y0 = 26f + t * 238f + (float)(r.NextDouble() * 3 - 1.5);
                float baseLen = 10f + (float)Math.Pow(t, 0.95) * 96f;
                int count = 5 + (int)(t * 8);
                double phase = i * 2.3999632 + r.NextDouble() * 0.4;
                for (int b = 0; b < count; b++)
                {
                    double th = phase + (double)b / count * Math.PI * 2 + (r.NextDouble() * 0.36 - 0.18);
                    float len = baseLen * (0.86f + (float)r.NextDouble() * 0.24f);
                    PineBranch pb = new PineBranch();
                    pb.Y0 = y0;
                    pb.Dx = (float)Math.Cos(th);
                    pb.Dz = (float)Math.Sin(th);
                    pb.Len = len;
                    pb.Droop = len * (0.14f + t * 0.11f);
                    pb.T = t;
                    pb.Pal = r.NextDouble() < 0.35 ? 1 : 0;
                    pineBranches.Add(pb);
                }
            }
        }

        private void DisposeBoughSprites()
        {
            if (sideBoughSprites != null)
            {
                for (int p = 0; p < 2; p++)
                    for (int l = 0; l < BOUGH_LEVELS; l++)
                        if (sideBoughSprites[p, l] != null) sideBoughSprites[p, l].Dispose();
                sideBoughSprites = null;
            }
            if (frontTuftSprites != null)
            {
                for (int p = 0; p < 2; p++)
                    for (int l = 0; l < BOUGH_LEVELS; l++)
                        if (frontTuftSprites[p, l] != null) frontTuftSprites[p, l].Dispose();
                frontTuftSprites = null;
            }
            if (leaderSprite != null) { leaderSprite.Dispose(); leaderSprite = null; }
        }

        // 사전 렌더링: 실사 솔잎 가지 스프라이트 (눈 쌓임이 가지에 일체형으로 붙어 함께 회전)
        private void RebuildBoughSprites(float effSnow)
        {
            EnsurePineBranches();
            DisposeBoughSprites();
            cachedSpriteSnow = effSnow;

            sideBoughSprites = new Bitmap[2, BOUGH_LEVELS];
            frontTuftSprites = new Bitmap[2, BOUGH_LEVELS];

            for (int pal = 0; pal < 2; pal++)
            {
                Color[] bins = needlePalettes[pal];
                for (int lvl = 0; lvl < BOUGH_LEVELS; lvl++)
                {
                    float baseL = BOUGH_LIGHTS[lvl];

                    // 1. 측면 솔잎 가지 스프라이트 (110x46 @ 2x, 앵커 (10, 18))
                    Bitmap sb = new Bitmap(220, 92, PixelFormat.Format32bppArgb);
                    using (Graphics g = Graphics.FromImage(sb))
                    {
                        g.SmoothingMode = SmoothingMode.AntiAlias;
                        g.Clear(Color.Transparent);
                        g.ScaleTransform(2f, 2f);
                        Random r = new Random(1000 + pal * 100 + lvl * 17);

                        using (Pen stemP = new Pen(Color.FromArgb(24 + (int)(36 * baseL), 16 + (int)(22 * baseL), 9 + (int)(12 * baseL)), 1.5f))
                        {
                            stemP.StartCap = LineCap.Round; stemP.EndCap = LineCap.Round;
                            PointF[] pts = new PointF[9];
                            for (int k = 0; k <= 8; k++)
                            {
                                float s = k / 8f;
                                pts[k] = new PointF(10f + 92f * s, 18f + 11f * (2.0f * s - 1.1f * s * s));
                            }
                            g.DrawLines(stemP, pts);
                        }

                        for (int i = 0; i < 210; i++)
                        {
                            float s = 1f - (float)Math.Pow(r.NextDouble(), 1.45) * 0.92f;
                            float px = 10f + 92f * s;
                            float py = 18f + 11f * (2.0f * s - 1.1f * s * s);
                            float spreadY = (3.0f + 11.5f * (float)Math.Sqrt(s)) * (float)(r.NextDouble() * 2 - 1);
                            int side = spreadY < 0 ? -1 : 1;
                            double na = 0.14 + side * (0.48 + r.NextDouble() * 0.72);
                            float nl = 3.2f + (float)r.NextDouble() * 4.4f * (0.65f + 0.45f * s);
                            float L = Math.Max(0f, Math.Min(0.999f, baseL * (0.46f + 0.54f * s) + (float)(r.NextDouble() * 0.22 - 0.11) - (spreadY > 0 ? 0.12f : -0.05f)));
                            using (Pen np = new Pen(bins[(int)(L * NEEDLE_BINS)], 1.15f))
                            {
                                np.StartCap = LineCap.Round; np.EndCap = LineCap.Round;
                                g.DrawLine(np, px, py + spreadY * 0.45f, px + (float)Math.Cos(na) * nl, py + spreadY * 0.45f + (float)Math.Sin(na) * nl);
                            }
                        }

                        if (effSnow > 0.01f)
                        {
                            float sz = 0.55f + effSnow * 0.65f;
                            float aSc = 0.55f + effSnow * 0.45f;
                            float sl = 0.52f + baseL * 0.48f;
                            using (SolidBrush shB = new SolidBrush(Color.FromArgb((int)(165 * aSc), (int)(88 + 100 * sl), (int)(110 + 102 * sl), (int)(142 + 95 * sl))))
                            using (SolidBrush topB = new SolidBrush(Color.FromArgb((int)(235 * aSc), (int)(168 + 87 * sl), (int)(186 + 69 * sl), (int)(212 + 43 * sl))))
                            using (SolidBrush hiB = new SolidBrush(Color.FromArgb((int)(225 * aSc), 255, 255, 255)))
                            {
                                int puffs = 5 + (int)(effSnow * 6);
                                for (int k = 0; k < puffs; k++)
                                {
                                    float s = 0.18f + (k + (float)r.NextDouble() * 0.4f) / puffs * 0.78f;
                                    float sx = 10f + 92f * s;
                                    float sy = 18f + 11f * (2.0f * s - 1.1f * s * s) - 3.6f * (0.5f + 0.5f * s);
                                    float rw = (4.8f + (float)r.NextDouble() * 3.8f) * (0.65f + 0.45f * s) * sz;
                                    float rh = rw * 0.40f;
                                    g.FillEllipse(shB, sx - rw, sy - rh * 0.35f, rw * 2f, rh * 1.45f);
                                    g.FillEllipse(topB, sx - rw * 0.92f, sy - rh * 0.75f, rw * 1.84f, rh * 1.35f);
                                    if (baseL > 0.5f) g.FillEllipse(hiB, sx - rw * 0.55f, sy - rh * 0.55f, rw * 0.95f, rh * 0.6f);
                                }
                            }
                        }
                    }
                    sideBoughSprites[pal, lvl] = sb;

                    // 2. 정면 솔잎 뭉치 스프라이트 (56x42 @ 2x, 중심 (28, 22))
                    Bitmap ft = new Bitmap(112, 84, PixelFormat.Format32bppArgb);
                    using (Graphics g = Graphics.FromImage(ft))
                    {
                        g.SmoothingMode = SmoothingMode.AntiAlias;
                        g.Clear(Color.Transparent);
                        g.ScaleTransform(2f, 2f);
                        Random r = new Random(2000 + pal * 100 + lvl * 19);

                        for (int i = 0; i < 125; i++)
                        {
                            double ang = r.NextDouble() * Math.PI * 2;
                            float dist = (float)Math.Sqrt(r.NextDouble()) * 13f;
                            float sx = 28f + (float)Math.Cos(ang) * dist * 1.15f;
                            float sy = 22f + (float)Math.Sin(ang) * dist * 0.75f;
                            float nl = 3.5f + (float)r.NextDouble() * 4.5f;
                            float L = Math.Max(0f, Math.Min(0.999f, baseL * (0.55f + 0.45f * (dist / 13f)) + (float)(r.NextDouble() * 0.22 - 0.11) - (float)Math.Sin(ang) * 0.12f));
                            using (Pen np = new Pen(bins[(int)(L * NEEDLE_BINS)], 1.2f))
                            {
                                np.StartCap = LineCap.Round; np.EndCap = LineCap.Round;
                                g.DrawLine(np, sx, sy, sx + (float)Math.Cos(ang) * nl, sy + (float)Math.Sin(ang) * nl + 0.9f);
                            }
                        }

                        if (effSnow > 0.01f)
                        {
                            float sz = 0.55f + effSnow * 0.65f;
                            float aSc = 0.55f + effSnow * 0.45f;
                            float sl = 0.55f + baseL * 0.45f;
                            using (SolidBrush shB = new SolidBrush(Color.FromArgb((int)(160 * aSc), (int)(92 + 100 * sl), (int)(115 + 100 * sl), (int)(145 + 95 * sl))))
                            using (SolidBrush topB = new SolidBrush(Color.FromArgb((int)(235 * aSc), (int)(172 + 83 * sl), (int)(190 + 65 * sl), (int)(215 + 40 * sl))))
                            using (SolidBrush hiB = new SolidBrush(Color.FromArgb((int)(225 * aSc), 255, 255, 255)))
                            {
                                float rw = 11.5f * sz, rh = 4.6f * sz;
                                g.FillEllipse(shB, 28f - rw, 15.5f - rh * 0.4f, rw * 2f, rh * 1.4f);
                                g.FillEllipse(topB, 28f - rw * 0.92f, 14.5f - rh * 0.7f, rw * 1.84f, rh * 1.3f);
                                g.FillEllipse(hiB, 28f - rw * 0.5f, 13.8f - rh * 0.45f, rw * 0.9f, rh * 0.6f);
                            }
                        }
                    }
                    frontTuftSprites[pal, lvl] = ft;
                }
            }

            // 3. 꼭대기 새순 스프라이트 (24x32 @ 2x)
            leaderSprite = new Bitmap(48, 64, PixelFormat.Format32bppArgb);
            using (Graphics g = Graphics.FromImage(leaderSprite))
            {
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.Clear(Color.Transparent);
                g.ScaleTransform(2f, 2f);
                Random r = new Random(4242);
                using (Pen stem = new Pen(ColorTranslator.FromHtml("#1E140B"), 1.1f))
                    g.DrawLine(stem, 12f, 4f, 12f, 30f);
                Color[] pal0 = needlePalettes[0];
                for (int i = 0; i < 65; i++)
                {
                    float s = (float)r.NextDouble();
                    float px = 12f + (float)(r.NextDouble() - 0.5) * 1.4f;
                    float py = 5f + s * 23f;
                    int side = r.NextDouble() < 0.5 ? -1 : 1;
                    double na = -Math.PI / 2 + side * (0.45 + r.NextDouble() * 0.9);
                    float nl = (1.8f + (float)r.NextDouble() * 2.6f) * (0.55f + s * 0.6f);
                    float L = Math.Max(0f, Math.Min(0.999f, 0.66f + (float)r.NextDouble() * 0.28f - s * 0.16f));
                    using (Pen p = new Pen(pal0[(int)(L * NEEDLE_BINS)], 0.9f))
                    {
                        p.StartCap = LineCap.Round; p.EndCap = LineCap.Round;
                        g.DrawLine(p, px, py, px + (float)Math.Cos(na) * nl, py + (float)Math.Sin(na) * nl);
                    }
                }
                if (effSnow > 0.01f)
                {
                    float sz = 0.55f + effSnow * 0.65f;
                    float aSc = 0.55f + effSnow * 0.45f;
                    using (SolidBrush cSw = new SolidBrush(Color.FromArgb((int)(242 * aSc), 250, 252, 255)))
                        g.FillEllipse(cSw, 12f - 2.6f * sz, 3.2f, 5.2f * sz, 2.8f * sz);
                }
            }
        }

        // 실시간 3D 회전 전나무 렌더링 (오너먼트와 동일한 각도로 회전, 화분·기둥은 고정)
        private void DrawRotatingPineTree(Graphics g, double angle)
        {
            if (sideBoughSprites == null) RebuildBoughSprites(treeSnowEnabled ? treeSnowLevel : 0f);
            float cosA = (float)Math.Cos(angle);
            float sinA = (float)Math.Sin(angle);
            const float LX = -0.18f, LY = -0.68f, LZ = 0.71f;

            List<RotatedBranch> rot = new List<RotatedBranch>(pineBranches.Count);
            for (int i = 0; i < pineBranches.Count; i++)
            {
                PineBranch br = pineBranches[i];
                float rdx = br.Dx * cosA - br.Dz * sinA;
                float rdz = br.Dx * sinA + br.Dz * cosA;
                float nl = (float)Math.Sqrt(rdx * rdx + 0.1225f + rdz * rdz);
                float diff = Math.Max(0f, (rdx * LX - 0.35f * LY + rdz * LZ) / nl);
                float depth = (rdz + 1f) * 0.5f;
                float light = Math.Min(0.99f, 0.28f + 0.66f * (0.44f + 0.56f * diff) * (0.48f + 0.52f * depth) + (1f - br.T) * 0.06f);
                int bin = Math.Max(0, Math.Min(BOUGH_LEVELS - 1, (int)(light * BOUGH_LEVELS)));
                rot.Add(new RotatedBranch { Br = br, Rdx = rdx, Rdz = rdz, LightBin = bin });
            }
            rot.Sort((a, b) => a.Rdz.CompareTo(b.Rdz));

            bool coreDrawn = false;
            for (int i = 0; i < rot.Count; i++)
            {
                RotatedBranch rb = rot[i];
                if (!coreDrawn && rb.Rdz >= -0.04f)
                {
                    DrawInnerPineCore(g);
                    coreDrawn = true;
                }
                PineBranch br = rb.Br;
                float absX = Math.Abs(rb.Rdx);
                float scaleY = 0.52f + 0.52f * br.T;

                // 끊김 없는 연속 스케일링으로 부드러운 3D 가지 회전
                if (absX > 0.06f)
                {
                    float scaleX = (br.Len / 92f) * (0.14f + 0.86f * absX);
                    GraphicsState st = g.Save();
                    g.TranslateTransform(160f, br.Y0 + rb.Rdz * br.Len * 0.08f);
                    g.ScaleTransform(rb.Rdx >= 0f ? scaleX : -scaleX, scaleY);
                    g.DrawImage(sideBoughSprites[br.Pal, rb.LightBin], -10f, -18f, 110f, 46f);
                    g.Restore(st);
                }

                float tuftVis = Math.Max(0f, Math.Min(1f, (rb.Rdz - 0.05f) / 0.45f)) * Math.Max(0f, Math.Min(1f, (0.88f - absX) / 0.35f));
                if (tuftVis > 0.04f)
                {
                    float tx = 160f + rb.Rdx * br.Len * 0.88f;
                    float ty = br.Y0 + br.Droop * 0.85f + rb.Rdz * br.Len * 0.10f;
                    float ts = (0.36f + 0.62f * br.T) * (0.35f + 0.65f * tuftVis);
                    float w = 56f * ts, h = 42f * ts;
                    g.DrawImage(frontTuftSprites[br.Pal, rb.LightBin], tx - w * 0.5f, ty - h * 0.52f, w, h);
                }
            }
            if (!coreDrawn) DrawInnerPineCore(g);
            if (leaderSprite != null) g.DrawImage(leaderSprite, 148f, 5f, 24f, 32f);
        }

        private void DrawInnerPineCore(Graphics g)
        {
            PointF[] corePts = new PointF[]
            {
                new PointF(160f, 24f),
                new PointF(108f, 278f),
                new PointF(160f, 290f),
                new PointF(212f, 278f)
            };
            using (GraphicsPath vp = new GraphicsPath())
            {
                vp.AddPolygon(corePts);
                using (PathGradientBrush pg = new PathGradientBrush(vp))
                {
                    pg.CenterPoint = new PointF(160f, 175f);
                    pg.CenterColor = ColorTranslator.FromHtml("#0D2414");
                    pg.SurroundColors = new Color[] { ColorTranslator.FromHtml("#030A05") };
                    g.FillPath(pg, vp);
                }
            }
        }

        // 3D 원뿔 표면 회전 투영 도우미 (앞/뒤 + 좌우 측면 빈틈 보강까지 360도 빈틈없이 배치)
        private static readonly double[] CONE_PHASES = new double[] { 0.0, Math.PI, Math.PI * 0.5, -Math.PI * 0.5 };

        private static bool ProjectOnCone(float x0, float y0, double angle, int copyIdx, int itemIdx, out float px, out float py, out float pz, out float pScale)
        {
            float rad = Math.Max(6f, TreeHalfW(y0) * 0.90f);
            float nx = Math.Max(-0.95f, Math.Min(0.95f, (x0 - 160f) / rad));
            if (copyIdx >= 2 && Math.Abs(nx) > 0.62f)
            {
                px = py = pz = pScale = 0f;
                return false;
            }
            double baseTh = Math.Acos(nx) + CONE_PHASES[copyIdx];
            float yOff = 0f;
            if (copyIdx == 1) yOff = (x0 > 160f) ? 3f : -3f;
            else if (copyIdx == 2) yOff = (itemIdx % 2 == 0) ? 4f : -4f;
            else if (copyIdx == 3) yOff = (itemIdx % 2 == 0) ? -4f : 4f;
            float yUse = Math.Max(34f, Math.Min(302f, y0 + yOff));
            double th = baseTh + angle;
            px = 160f + (float)Math.Cos(th) * rad;
            pz = (float)Math.Sin(th);
            py = yUse + (pz - (float)Math.Sin(baseTh)) * rad * 0.08f;
            pScale = 0.86f + 0.16f * pz;
            return true;
        }

        private void DrawCrystalIcicles(Graphics g, Color icicleColor, double angle)
        {
            using (SolidBrush bodyBrush = new SolidBrush(Color.FromArgb(215, icicleColor)))
            using (SolidBrush specBrush = new SolidBrush(Color.FromArgb(245, 255, 255, 255)))
            using (Pen threadPen = new Pen(Color.FromArgb(135, 240, 220, 175), 0.8f))
            {
                for (int i = 0; i < icicles.Length; i++)
                {
                    for (int copy = 0; copy < 4; copy++)
                    {
                        float px, py, pz, pScale;
                        if (!ProjectOnCone(icicles[i][0], icicles[i][1], angle, copy, i, out px, out py, out pz, out pScale)) continue;
                        if (pz < -0.10f) continue;
                        float len = icicles[i][2] * pScale;

                        g.DrawLine(threadPen, px, py, px, py + len);
                        int beads = 5;
                        for (int b = 0; b < beads; b++)
                        {
                            float frac = (float)b / beads;
                            float by = py + frac * (len - 5f * pScale);
                            float br = 2.1f * pScale * (1f - frac * 0.55f);
                            g.FillEllipse(bodyBrush, px - br, by, br * 2f, br * 2.4f);
                            g.FillEllipse(specBrush, px - br * 0.45f, by + br * 0.3f, br * 0.7f, br * 0.7f);
                        }
                    }
                }
            }
        }

        private static Color BrightenColor(Color c, int delta)
        {
            return Color.FromArgb(c.A, Math.Min(255, c.R + delta), Math.Min(255, c.G + delta), Math.Min(255, c.B + delta));
        }

        private struct ProjectedBauble
        {
            public float X, Y, Z, R;
            public int Index;
            public bool IsSecondary, IsGlitter;
        }

        // 실사 유리 오너먼트 (차분한 새틴 유리 광택 + 360도 부드러운 3D 회전)
        private void DrawRealisticBaubles(Graphics g, OrnamentTheme theme, double angle, float effSnow)
        {
            List<ProjectedBauble> vis = new List<ProjectedBauble>(baubles.Length * 2);
            for (int i = 0; i < baubles.Length; i++)
            {
                BaubleSpec b = baubles[i];
                for (int copy = 0; copy < 4; copy++)
                {
                    float px, py, pz, pScale;
                    if (!ProjectOnCone(b.X, b.Y, angle, copy, i, out px, out py, out pz, out pScale)) continue;
                    if (pz < -0.18f) continue;
                    float edgeScale = Math.Max(0f, Math.Min(1f, (pz + 0.18f) / 0.24f));
                    if (edgeScale < 0.15f) continue;
                    bool sec = (copy >= 2 && i % 2 == 1) ? !b.IsSecondary : b.IsSecondary;
                    vis.Add(new ProjectedBauble
                    {
                        X = px, Y = py, Z = pz, R = b.R * pScale * (0.45f + 0.55f * edgeScale),
                        Index = i + copy * 37, IsSecondary = sec, IsGlitter = b.IsGlitter
                    });
                }
            }
            vis.Sort((a, b) => a.Z.CompareTo(b.Z));

            int dustAlpha = (int)(205 * (0.35f + effSnow * 0.65f));
            float dustHScale = 0.55f + effSnow * 0.65f;
            using (SolidBrush dustBrush = new SolidBrush(Color.FromArgb(dustAlpha, 248, 252, 255)))
            using (Pen tp = new Pen(Color.FromArgb(135, 200, 170, 110), 0.5f))
            using (SolidBrush hz = new SolidBrush(Color.FromArgb(62, 0, 0, 0)))
            using (SolidBrush hl = new SolidBrush(Color.FromArgb(20, 255, 255, 255)))
            using (SolidBrush spec = new SolidBrush(Color.FromArgb(192, 255, 255, 255)))
            using (SolidBrush warm = new SolidBrush(Color.FromArgb(165, 255, 218, 148)))
            {
                for (int vi = 0; vi < vis.Count; vi++)
                {
                    ProjectedBauble b = vis[vi];
                    Color mainC = b.IsSecondary ? theme.SecondaryMain : theme.PrimaryMain;
                    Color darkC = b.IsSecondary ? theme.SecondaryDark : theme.PrimaryDark;
                    Color lightC = b.IsSecondary ? theme.SecondaryLight : theme.PrimaryLight;
                    bool matte = (!b.IsGlitter && b.Index % 3 == 0);

                    // 부드러운 접촉 그림자
                    using (GraphicsPath sp = new GraphicsPath())
                    {
                        float sr = b.R * 1.22f;
                        sp.AddEllipse(b.X + 1.5f - sr, b.Y + 2.4f - sr, sr * 2f, sr * 2f);
                        using (PathGradientBrush pg = new PathGradientBrush(sp))
                        {
                            pg.CenterColor = Color.FromArgb(118, 0, 0, 0);
                            pg.SurroundColors = new Color[] { Color.FromArgb(0, 0, 0, 0) };
                            g.FillPath(pg, sp);
                        }
                    }

                    // 걸이 실 + 골드 캡
                    g.DrawLine(tp, b.X, b.Y - b.R - 2.4f, b.X + 0.6f, b.Y - b.R - 6.0f);
                    RectangleF capR = new RectangleF(b.X - 2.3f, b.Y - b.R - 2.5f, 4.6f, 3.0f);
                    using (LinearGradientBrush cb = new LinearGradientBrush(capR, ColorTranslator.FromHtml("#6B4E14"), ColorTranslator.FromHtml("#4A340A"), LinearGradientMode.Horizontal))
                    {
                        ColorBlend bl = new ColorBlend();
                        bl.Colors = new Color[] { ColorTranslator.FromHtml("#6B4E14"), ColorTranslator.FromHtml("#ECD388"), ColorTranslator.FromHtml("#B8902F"), ColorTranslator.FromHtml("#4A340A") };
                        bl.Positions = new float[] { 0f, 0.35f, 0.6f, 1f };
                        cb.InterpolationColors = bl;
                        g.FillRectangle(cb, capR);
                    }

                    // 차분하고 깊은 유리 구체 (미리보기와 1:1 매칭)
                    RectangleF rect = new RectangleF(b.X - b.R, b.Y - b.R, b.R * 2f, b.R * 2f);
                    using (GraphicsPath body = new GraphicsPath())
                    {
                        body.AddEllipse(rect);
                        g.SetClip(body, CombineMode.Replace);

                        float grR = b.R * 1.24f;
                        using (GraphicsPath gradEllipse = new GraphicsPath())
                        {
                            gradEllipse.AddEllipse(b.X + b.R * 0.10f - grR, b.Y + b.R * 0.12f - grR, grR * 2f, grR * 2f);
                            using (PathGradientBrush pgb = new PathGradientBrush(gradEllipse))
                            {
                                pgb.CenterPoint = new PointF(b.X - b.R * 0.36f, b.Y - b.R * 0.40f);
                                ColorBlend blend = new ColorBlend();
                                blend.Colors = new Color[] { darkC, mainC, lightC, BrightenColor(lightC, 8) };
                                blend.Positions = new float[] { 0f, 0.34f, 0.78f, 1f };
                                pgb.InterpolationColors = blend;
                                g.FillPath(pgb, gradEllipse);
                            }
                        }

                        if (!matte)
                        {
                            g.FillEllipse(hz, b.X - b.R * 1.1f, b.Y + b.R * 0.12f, b.R * 2.2f, b.R * 1.05f);
                            g.FillEllipse(hl, b.X - b.R * 1.05f, b.Y - b.R * 0.02f, b.R * 2.1f, b.R * 0.14f);
                        }
                        using (Pen rimPen = new Pen(Color.FromArgb(matte ? 40 : 82, 255, 214, 155), Math.Max(0.9f, b.R * 0.13f)))
                        {
                            g.DrawArc(rimPen, b.X - b.R * 0.93f, b.Y - b.R * 0.93f, b.R * 1.86f, b.R * 1.86f, -20f, 130f);
                        }
                        g.ResetClip();
                    }

                    if (b.IsGlitter)
                    {
                        Random gr = new Random(b.Index * 97 + 13);
                        for (int k = 0; k < 16; k++)
                        {
                            double ang = gr.NextDouble() * Math.PI * 2;
                            double dist = Math.Sqrt(gr.NextDouble()) * b.R * 0.85;
                            float sz = 0.6f + (float)gr.NextDouble() * 0.9f;
                            int alpha = 80 + (int)(gr.NextDouble() * 115);
                            using (SolidBrush spk = new SolidBrush(Color.FromArgb(alpha, 255, 248, 224)))
                                g.FillRectangle(spk, b.X + (float)(Math.Cos(ang) * dist) - sz / 2f, b.Y + (float)(Math.Sin(ang) * dist) - sz / 2f, sz, sz);
                        }
                    }

                    // 은은한 상단 광택 + 절제된 창문 반사 하이라이트
                    float hx = b.X - b.R * 0.36f, hy = b.Y - b.R * 0.40f;
                    float hr = b.R * (matte ? 0.50f : 0.38f);
                    using (GraphicsPath hp = new GraphicsPath())
                    {
                        hp.AddEllipse(hx - hr, hy - hr, hr * 2f, hr * 2f);
                        using (PathGradientBrush hpg = new PathGradientBrush(hp))
                        {
                            int ha = matte ? 65 : (b.IsGlitter ? 92 : 148);
                            hpg.CenterColor = Color.FromArgb(ha, 255, 255, 255);
                            hpg.SurroundColors = new Color[] { Color.FromArgb(0, 255, 255, 255) };
                            g.FillPath(hpg, hp);
                        }
                    }
                    if (!matte && !b.IsGlitter)
                    {
                        GraphicsState sst = g.Save();
                        g.TranslateTransform(b.X - b.R * 0.38f, b.Y - b.R * 0.42f);
                        g.RotateTransform(-34f);
                        g.FillEllipse(spec, -b.R * 0.11f, -b.R * 0.065f, b.R * 0.22f, b.R * 0.13f);
                        g.Restore(sst);

                        float d1 = Math.Max(0.5f, b.R * 0.055f), d2 = Math.Max(0.4f, b.R * 0.042f);
                        g.FillEllipse(warm, b.X + b.R * 0.40f - d1, b.Y - b.R * 0.08f - d1, d1 * 2f, d1 * 2f);
                        g.FillEllipse(warm, b.X + b.R * 0.16f - d2, b.Y + b.R * 0.48f - d2, d2 * 2f, d2 * 2f);
                    }
                    if (effSnow > 0.01f && b.R >= 6.0f)
                    {
                        g.FillEllipse(dustBrush, b.X - b.R * 0.56f, b.Y - b.R - 0.6f, b.R * 1.12f, b.R * 0.40f * dustHScale);
                    }
                }
            }
        }

        // 실사 벨벳 리본 (360도 3D 회전 투영 + 원근 너비 압축)
        private void DrawVelvetBows(Graphics g, OrnamentTheme theme, double angle)
        {
            for (int i = 0; i < bowPositions.Length; i++)
            {
                for (int copy = 0; copy < 4; copy++)
                {
                    float px, py, pz, pScale;
                    if (!ProjectOnCone(bowPositions[i].X, bowPositions[i].Y, angle, copy, i, out px, out py, out pz, out pScale)) continue;
                    if (pz < -0.05f) continue;

                    GraphicsState st = g.Save();
                    float sx = pScale * (0.48f + 0.52f * Math.Max(0f, pz));
                    g.TranslateTransform(px, py);
                    g.ScaleTransform(sx, pScale);

                    using (GraphicsPath sp = new GraphicsPath())
                    {
                        sp.AddEllipse(-16f, -5f, 32f, 18f);
                        using (PathGradientBrush pg = new PathGradientBrush(sp))
                        {
                            pg.CenterColor = Color.FromArgb(125, 0, 0, 0);
                            pg.SurroundColors = new Color[] { Color.FromArgb(0, 0, 0, 0) };
                            g.FillPath(pg, sp);
                        }
                    }

                    using (LinearGradientBrush tailB = new LinearGradientBrush(new RectangleF(-12f, 0f, 24f, 26f), theme.BowMain, theme.BowDark, LinearGradientMode.Vertical))
                    {
                        g.FillPolygon(tailB, new PointF[] { new PointF(-1, 2), new PointF(-10, 22), new PointF(-5, 24), new PointF(1, 5) });
                        g.FillPolygon(tailB, new PointF[] { new PointF(1, 2), new PointF(11, 23), new PointF(6, 25), new PointF(-1, 5) });
                    }

                    using (LinearGradientBrush loopB = new LinearGradientBrush(new RectangleF(-18f, -10f, 36f, 18f), theme.BowHighlight, theme.BowDark, LinearGradientMode.Vertical))
                    {
                        ColorBlend cb = new ColorBlend();
                        cb.Colors = new Color[] { theme.BowHighlight, theme.BowMain, theme.BowDark };
                        cb.Positions = new float[] { 0f, 0.45f, 1f };
                        loopB.InterpolationColors = cb;
                        using (GraphicsPath lLoop = new GraphicsPath())
                        {
                            lLoop.AddBezier(0, 0, -10, -10, -18, 2, -10, 7);
                            lLoop.AddLine(-10, 7, 0, 2);
                            g.FillPath(loopB, lLoop);
                        }
                        using (GraphicsPath rLoop = new GraphicsPath())
                        {
                            rLoop.AddBezier(0, 0, 10, -10, 18, 2, 10, 7);
                            rLoop.AddLine(10, 7, 0, 2);
                            g.FillPath(loopB, rLoop);
                        }
                    }

                    using (SolidBrush fold = new SolidBrush(Color.FromArgb(72, 0, 0, 0)))
                    {
                        g.FillEllipse(fold, -9.2f, -0.5f, 6.4f, 4f);
                        g.FillEllipse(fold, 2.8f, -0.5f, 6.4f, 4f);
                    }

                    using (Pen hiPen = new Pen(Color.FromArgb(90, theme.BowHighlight), 1.0f))
                    {
                        g.DrawArc(hiPen, -13, -5, 11, 8, 185, 130);
                        g.DrawArc(hiPen, 2, -5, 11, 8, 225, 130);
                    }

                    using (GraphicsPath kp = new GraphicsPath())
                    {
                        kp.AddEllipse(-3.6f, -3.6f, 7.2f, 7.2f);
                        using (PathGradientBrush kg = new PathGradientBrush(kp))
                        {
                            kg.CenterPoint = new PointF(-0.8f, -0.8f);
                            kg.CenterColor = theme.BowHighlight;
                            kg.SurroundColors = new Color[] { theme.BowDark };
                            g.FillPath(kg, kp);
                        }
                    }

                    g.Restore(st);
                }
            }
        }

        private Color HsvToColor(double hue, double sat, double val)
        {
            double h = ((hue % 360.0) + 360.0) % 360.0;
            double c = val * sat;
            double x = c * (1.0 - Math.Abs((h / 60.0) % 2.0 - 1.0));
            double m = val - c;
            double r = 0, g = 0, b = 0;
            if (h < 60) { r = c; g = x; }
            else if (h < 120) { r = x; g = c; }
            else if (h < 180) { g = c; b = x; }
            else if (h < 240) { g = x; b = c; }
            else if (h < 300) { r = x; b = c; }
            else { r = c; b = x; }
            return Color.FromArgb(
                (int)Math.Round((r + m) * 255),
                (int)Math.Round((g + m) * 255),
                (int)Math.Round((b + m) * 255)
            );
        }

        // ===== 버전 2 신규 오브젝트: 로맨틱 대관람차 (5가지 테마 전체 색상 연동 · 첨부 레퍼런스 기반) =====
        private struct FerrisPalette
        {
            public Color Spoke, RimOuter, RimTrim;
            public Color LegFill, LegBorder, Pedestal;
            public Color GondolaLight, GondolaMain, GondolaDark;
            public Color BowLight, BowMain, BowDark;
            public Color Accent, AuraGlow, LampGlow;
        }

        private FerrisPalette GetFerrisPalette()
        {
            FerrisPalette p = new FerrisPalette();
            if (currentThemeKey == "gold")
            {
                // 금색: 번쩍이는 로열 앰버-브론즈 & 샴페인 골드
                p.Spoke = ColorTranslator.FromHtml("#F0C264");
                p.RimOuter = ColorTranslator.FromHtml("#D8822A");
                p.RimTrim = ColorTranslator.FromHtml("#F8D47C");
                p.LegFill = ColorTranslator.FromHtml("#A84E14");
                p.LegBorder = ColorTranslator.FromHtml("#F5CC70");
                p.Pedestal = ColorTranslator.FromHtml("#C89236");
                p.GondolaLight = ColorTranslator.FromHtml("#E69238");
                p.GondolaMain = ColorTranslator.FromHtml("#B85A18");
                p.GondolaDark = ColorTranslator.FromHtml("#642806");
                p.BowLight = ColorTranslator.FromHtml("#F09438");
                p.BowMain = ColorTranslator.FromHtml("#B84E10");
                p.BowDark = ColorTranslator.FromHtml("#5A2004");
                p.Accent = ColorTranslator.FromHtml("#F5CC70");
                p.AuraGlow = Color.FromArgb(42, 225, 130, 40);
                p.LampGlow = Color.FromArgb(255, 200, 95);
            }
            else if (currentThemeKey == "white")
            {
                // 흰색: 순백 펄 아이보리 & 샴페인 실버
                p.Spoke = ColorTranslator.FromHtml("#F6F3EC");
                p.RimOuter = ColorTranslator.FromHtml("#FFFFFF");
                p.RimTrim = ColorTranslator.FromHtml("#DCD5C8");
                p.LegFill = ColorTranslator.FromHtml("#F4F0E8");
                p.LegBorder = ColorTranslator.FromHtml("#CFC7B8");
                p.Pedestal = ColorTranslator.FromHtml("#D6CEC0");
                p.GondolaLight = ColorTranslator.FromHtml("#FFFFFF");
                p.GondolaMain = ColorTranslator.FromHtml("#ECE7DE");
                p.GondolaDark = ColorTranslator.FromHtml("#B5AEA2");
                p.BowLight = ColorTranslator.FromHtml("#FFFFFF");
                p.BowMain = ColorTranslator.FromHtml("#EAE3D6");
                p.BowDark = ColorTranslator.FromHtml("#ABA294");
                p.Accent = ColorTranslator.FromHtml("#C8DCEB");
                p.AuraGlow = Color.FromArgb(36, 230, 238, 250);
                p.LampGlow = Color.FromArgb(255, 228, 165);
            }
            else if (currentThemeKey == "purple")
            {
                // 보라색: 딥 로열 퍼플 & 샴페인 골드
                p.Spoke = ColorTranslator.FromHtml("#EAC46E");
                p.RimOuter = ColorTranslator.FromHtml("#6E1E8E");
                p.RimTrim = ColorTranslator.FromHtml("#F0CA74");
                p.LegFill = ColorTranslator.FromHtml("#641884");
                p.LegBorder = ColorTranslator.FromHtml("#ECC46A");
                p.Pedestal = ColorTranslator.FromHtml("#C89B42");
                p.GondolaLight = ColorTranslator.FromHtml("#A648C8");
                p.GondolaMain = ColorTranslator.FromHtml("#6E1C90");
                p.GondolaDark = ColorTranslator.FromHtml("#3A0850");
                p.BowLight = ColorTranslator.FromHtml("#B85AE0");
                p.BowMain = ColorTranslator.FromHtml("#6C1494");
                p.BowDark = ColorTranslator.FromHtml("#320448");
                p.Accent = ColorTranslator.FromHtml("#EAC46E");
                p.AuraGlow = Color.FromArgb(52, 130, 38, 175);
                p.LampGlow = Color.FromArgb(255, 206, 118);
            }
            else if (currentThemeKey == "blue")
            {
                // 파란색: 윈터 아이스 블루 & 프로스트 실버
                p.Spoke = ColorTranslator.FromHtml("#BCE4FA");
                p.RimOuter = ColorTranslator.FromHtml("#4EA8DE");
                p.RimTrim = ColorTranslator.FromHtml("#DCF2FF");
                p.LegFill = ColorTranslator.FromHtml("#4EA6DC");
                p.LegBorder = ColorTranslator.FromHtml("#D2EEFF");
                p.Pedestal = ColorTranslator.FromHtml("#80B4D6");
                p.GondolaLight = ColorTranslator.FromHtml("#88D4F8");
                p.GondolaMain = ColorTranslator.FromHtml("#388EC8");
                p.GondolaDark = ColorTranslator.FromHtml("#124472");
                p.BowLight = ColorTranslator.FromHtml("#5CC2F2");
                p.BowMain = ColorTranslator.FromHtml("#1874B2");
                p.BowDark = ColorTranslator.FromHtml("#08345E");
                p.Accent = ColorTranslator.FromHtml("#BCE6FF");
                p.AuraGlow = Color.FromArgb(48, 45, 135, 220);
                p.LampGlow = Color.FromArgb(195, 238, 255);
            }
            else
            {
                // 기본: 클래식 크리스마스 크림슨 레드 & 브라이트 골드
                p.Spoke = ColorTranslator.FromHtml("#F0C86E");
                p.RimOuter = ColorTranslator.FromHtml("#B01A20");
                p.RimTrim = ColorTranslator.FromHtml("#F4CC72");
                p.LegFill = ColorTranslator.FromHtml("#9E161C");
                p.LegBorder = ColorTranslator.FromHtml("#ECC264");
                p.Pedestal = ColorTranslator.FromHtml("#C8963A");
                p.GondolaLight = ColorTranslator.FromHtml("#DC363C");
                p.GondolaMain = ColorTranslator.FromHtml("#A6141A");
                p.GondolaDark = ColorTranslator.FromHtml("#520609");
                p.BowLight = ColorTranslator.FromHtml("#E62E36");
                p.BowMain = ColorTranslator.FromHtml("#A40E16");
                p.BowDark = ColorTranslator.FromHtml("#4A0408");
                p.Accent = ColorTranslator.FromHtml("#F0C86E");
                p.AuraGlow = Color.FromArgb(42, 180, 32, 36);
                p.LampGlow = Color.FromArgb(255, 200, 96);
            }
            return p;
        }

        private void ComputeBulbStyle(int idx, float px, float py, out Color haloColor, out Color coreColor, out float haloR, out int alpha, out int coreAlpha, out bool flare)
        {
            int li = Math.Abs(idx) % fairyLights.Length;
            double wave = 0.5 + 0.5 * Math.Sin(animPhase * lightSpeeds[li] * 12.0 + lightPhases[li]);
            haloColor = Color.FromArgb(255, 224, 152);
            coreColor = Color.FromArgb(255, 253, 240);
            haloR = (float)(3.6 + wave * 2.8);
            alpha = (int)(75 + wave * 120);
            coreAlpha = (int)(175 + wave * 80);
            flare = false;

            if (currentLightStyle == "multicolor")
            {
                int shift = (int)(animPhase * 0.45);
                Color mc = multiHaloColors[(Math.Abs(idx) + shift) % multiHaloColors.Length];
                wave = 0.5 + 0.5 * Math.Sin(animPhase * 1.45 + idx * 0.85);
                haloColor = mc;
                coreColor = Color.FromArgb(255, Math.Min(255, mc.R + 125), Math.Min(255, mc.G + 125), Math.Min(255, mc.B + 125));
                haloR = (float)(3.8 + wave * 3.0);
                alpha = (int)(80 + wave * 130);
                coreAlpha = (int)(180 + wave * 75);
            }
            else if (currentLightStyle == "aurora")
            {
                double hue = (py * 1.35 - animPhase * 42.0 + px * 0.35);
                Color ac = HsvToColor(hue, 0.72, 1.0);
                wave = 0.55 + 0.45 * Math.Sin(animPhase * 1.15 - py * 0.035);
                haloColor = ac;
                coreColor = Color.FromArgb(255, Math.Min(255, ac.R + 135), Math.Min(255, ac.G + 135), Math.Min(255, ac.B + 135));
                haloR = (float)(4.0 + wave * 3.0);
                alpha = (int)(85 + wave * 125);
                coreAlpha = (int)(185 + wave * 70);
            }
            else if (currentLightStyle == "candle")
            {
                wave = 0.5 + 0.5 * Math.Sin(animPhase * 0.78 + py * 0.015);
                haloColor = Color.FromArgb(255, 202, 112);
                coreColor = Color.FromArgb(255, 248, 214);
                haloR = (float)(4.2 + wave * 3.2);
                alpha = (int)(70 + wave * 125);
                coreAlpha = (int)(160 + wave * 90);
            }
            else if (currentLightStyle == "twinkle")
            {
                double raw = 0.5 + 0.5 * Math.Sin(animPhase * lightSpeeds[li] * 17.0 + lightPhases[li]);
                double sharp = Math.Pow(raw, 2.6);
                haloColor = Color.FromArgb(220, 244, 255);
                coreColor = Color.FromArgb(255, 255, 255);
                haloR = (float)(3.0 + sharp * 4.5);
                alpha = (int)(50 + sharp * 180);
                coreAlpha = (int)(130 + sharp * 125);
                flare = (sharp > 0.62);
            }

            haloR *= (0.78f + lightBrightness * 0.24f);
            alpha = Math.Max(0, Math.Min(255, (int)(alpha * lightBrightness)));
            coreAlpha = Math.Max(0, Math.Min(255, (int)(coreAlpha * Math.Min(1.25f, lightBrightness))));
        }

        private void DrawFerrisBulb(Graphics g, float px, float py, int idx, float sizeScale)
        {
            Color haloC, coreC;
            float haloR;
            int alpha, coreA;
            bool flare;
            ComputeBulbStyle(idx, px, py, out haloC, out coreC, out haloR, out alpha, out coreA, out flare);
            haloR *= sizeScale;

            using (SolidBrush outer = new SolidBrush(Color.FromArgb(alpha / 3, haloC.R, haloC.G, haloC.B)))
            using (SolidBrush inner = new SolidBrush(Color.FromArgb((int)(alpha * 0.72f), haloC.R, haloC.G, haloC.B)))
            using (SolidBrush core = new SolidBrush(Color.FromArgb(coreA, coreC.R, coreC.G, coreC.B)))
            {
                g.FillEllipse(outer, px - haloR, py - haloR, haloR * 2f, haloR * 2f);
                float ir = haloR * 0.55f;
                g.FillEllipse(inner, px - ir, py - ir, ir * 2f, ir * 2f);
                float cr = 1.25f * sizeScale;
                g.FillEllipse(core, px - cr, py - cr, cr * 2f, cr * 2f);
            }
            if (flare && lightBrightness > 0.45f)
            {
                int fa = Math.Min(255, (int)(165 * lightBrightness));
                using (Pen fp = new Pen(Color.FromArgb(fa, 255, 255, 255), 0.8f))
                {
                    g.DrawLine(fp, px - 4.2f, py, px + 4.2f, py);
                    g.DrawLine(fp, px, py - 4.2f, px, py + 4.2f);
                }
            }
        }

        private void DrawFerrisGondola(Graphics g, float gx, float gy, float swayRad, int idx, FerrisPalette pal, float effSnow)
        {
            GraphicsState st = g.Save();
            g.TranslateTransform(gx, gy);
            g.RotateTransform((float)(swayRad * 180.0 / Math.PI));

            // 1. 상단 메탈 연결 고리 & 행거
            using (Pen goldP = new Pen(pal.RimTrim, 1.2f))
            using (Pen darkGoldP = new Pen(pal.Pedestal, 0.9f))
            {
                g.DrawEllipse(goldP, -2.0f, -2.0f, 4.0f, 4.0f);
                g.DrawLine(darkGoldP, 0f, 2.0f, 0f, 5.5f);
                g.DrawLine(goldP, 0f, 5.0f, -5.5f, 8.5f);
                g.DrawLine(goldP, 0f, 5.0f, 5.5f, 8.5f);
            }

            // 2. 유리 캐빈 내부 은은한 조명 (조명 스타일/밝기 연동)
            Color haloC, coreC;
            float hr; int ha, ca; bool fl;
            ComputeBulbStyle(idx * 3 + 7, gx, gy + 16f, out haloC, out coreC, out hr, out ha, out ca, out fl);
            if (currentThemeKey == "blue" && currentLightStyle == "warm") haloC = pal.LampGlow;
            int cabA = Math.Max(55, Math.Min(215, (int)(135 * lightBrightness)));
            using (LinearGradientBrush cabBg = new LinearGradientBrush(
                new RectangleF(-8.5f, 12.5f, 17f, 10f),
                Color.FromArgb(cabA, haloC.R, haloC.G, haloC.B),
                Color.FromArgb(Math.Max(35, cabA / 2), pal.GondolaDark.R, pal.GondolaDark.G, pal.GondolaDark.B),
                LinearGradientMode.Vertical))
            {
                g.FillRectangle(cabBg, -8.5f, 12.5f, 17f, 9.5f);
            }
            using (SolidBrush winHi = new SolidBrush(Color.FromArgb(68, 255, 255, 255)))
            {
                g.FillRectangle(winHi, -7.2f, 13.5f, 3.2f, 7.2f);
            }
            using (Pen mullion = new Pen(pal.RimTrim, 0.9f))
            {
                g.DrawRectangle(mullion, -8.5f, 12.5f, 17f, 9.5f);
                g.DrawLine(mullion, -3.0f, 12.5f, -3.0f, 22.0f);
                g.DrawLine(mullion, 3.0f, 12.5f, 3.0f, 22.0f);
            }

            // 3. 테마 연동 둥근 하단 곤돌라 바디 + 메탈 트리밍
            using (GraphicsPath hull = new GraphicsPath())
            {
                hull.AddArc(-9.5f, 16.5f, 19f, 12.5f, 0, 180);
                hull.CloseFigure();
                using (LinearGradientBrush hb = new LinearGradientBrush(
                    new RectangleF(-9.5f, 21f, 19f, 8.5f),
                    pal.GondolaLight,
                    pal.GondolaDark,
                    LinearGradientMode.Horizontal))
                {
                    ColorBlend cb = new ColorBlend();
                    cb.Colors = new Color[] { pal.GondolaDark, pal.GondolaLight, pal.GondolaMain, pal.GondolaDark };
                    cb.Positions = new float[] { 0f, 0.32f, 0.68f, 1f };
                    hb.InterpolationColors = cb;
                    g.FillPath(hb, hull);
                }
                using (Pen rim = new Pen(pal.RimTrim, 1.05f))
                    g.DrawPath(rim, hull);
            }
            using (SolidBrush gem = new SolidBrush(pal.Accent))
                g.FillEllipse(gem, -2.0f, 23.8f, 4.0f, 3.0f);

            // 4. 테마 연동 돔 캐노피 지붕 + 메탈 트리밍
            using (GraphicsPath roof = new GraphicsPath())
            {
                roof.AddArc(-10.5f, 7.0f, 21f, 11.5f, 180, 180);
                roof.CloseFigure();
                using (LinearGradientBrush rb = new LinearGradientBrush(
                    new RectangleF(-10.5f, 7.0f, 21f, 6.5f),
                    pal.GondolaLight,
                    pal.GondolaDark,
                    LinearGradientMode.Vertical))
                {
                    g.FillPath(rb, roof);
                }
                using (Pen rTrim = new Pen(pal.RimTrim, 1.1f))
                {
                    g.DrawPath(rTrim, roof);
                    g.DrawLine(rTrim, -10.5f, 12.8f, 10.5f, 12.8f);
                }
            }
            using (SolidBrush finial = new SolidBrush(pal.RimTrim))
                g.FillEllipse(finial, -1.6f, 5.2f, 3.2f, 2.8f);

            // 5. 곤돌라 지붕 위 소복한 눈 쌓임
            if (effSnow > 0.01f)
            {
                float hSc = 0.55f + effSnow * 0.65f;
                int aSnow = (int)(225 * (0.45f + effSnow * 0.55f));
                using (SolidBrush sn = new SolidBrush(Color.FromArgb(aSnow, 248, 252, 255)))
                    g.FillEllipse(sn, -7.8f, 6.4f, 15.6f, 3.4f * hSc);
            }

            g.Restore(st);
        }

        private void DrawFerrisCenterBow(Graphics g, float cx, float cy, FerrisPalette pal)
        {
            // 1. 중앙 허브 바로크 필리그리 장식
            using (Pen filP = new Pen(pal.RimTrim, 1.3f))
            using (Pen filDark = new Pen(pal.Pedestal, 0.8f))
            {
                g.DrawBezier(filP, cx, cy - 10, cx - 10, cy - 28, cx - 12, cy - 38, cx, cy - 34);
                g.DrawBezier(filP, cx, cy - 10, cx + 10, cy - 28, cx + 12, cy - 38, cx, cy - 34);
                g.DrawBezier(filDark, cx, cy - 14, cx - 6, cy - 24, cx - 4, cy - 30, cx, cy - 26);
                g.DrawBezier(filDark, cx, cy - 14, cx + 6, cy - 24, cx + 4, cy - 30, cx, cy - 26);

                g.DrawBezier(filP, cx, cy + 12, cx - 9, cy + 30, cx - 10, cy + 44, cx, cy + 38);
                g.DrawBezier(filP, cx, cy + 12, cx + 9, cy + 30, cx + 10, cy + 44, cx, cy + 38);
            }

            // 2. 부드러운 그림자
            using (GraphicsPath sp = new GraphicsPath())
            {
                sp.AddEllipse(cx - 38f, cy - 14f, 76f, 36f);
                using (PathGradientBrush pg = new PathGradientBrush(sp))
                {
                    pg.CenterColor = Color.FromArgb(105, 18, 12, 8);
                    pg.SurroundColors = new Color[] { Color.FromArgb(0, 18, 12, 8) };
                    g.FillPath(pg, sp);
                }
            }

            // 3. 우아하게 늘어진 리본 꼬리 + 선명한 메탈 테두리
            using (LinearGradientBrush tailL = new LinearGradientBrush(new RectangleF(cx - 28f, cy, 28f, 48f), pal.BowLight, pal.BowDark, LinearGradientMode.ForwardDiagonal))
            using (LinearGradientBrush tailR = new LinearGradientBrush(new RectangleF(cx, cy, 28f, 48f), pal.BowMain, pal.BowDark, LinearGradientMode.BackwardDiagonal))
            using (Pen edgeP = new Pen(pal.RimTrim, 1.15f))
            {
                using (GraphicsPath pL = new GraphicsPath())
                {
                    pL.AddBezier(cx - 2, cy + 4, cx - 14, cy + 18, cx - 22, cy + 34, cx - 26, cy + 44);
                    pL.AddLine(cx - 26, cy + 44, cx - 14, cy + 41);
                    pL.AddBezier(cx - 14, cy + 41, cx - 10, cy + 28, cx - 4, cy + 16, cx + 1, cy + 7);
                    pL.CloseFigure();
                    g.FillPath(tailL, pL);
                    g.DrawPath(edgeP, pL);
                }
                using (GraphicsPath pR = new GraphicsPath())
                {
                    pR.AddBezier(cx + 2, cy + 4, cx + 14, cy + 18, cx + 22, cy + 34, cx + 26, cy + 44);
                    pR.AddLine(cx + 26, cy + 44, cx + 14, cy + 41);
                    pR.AddBezier(cx + 14, cy + 41, cx + 10, cy + 28, cx + 4, cy + 16, cx - 1, cy + 7);
                    pR.CloseFigure();
                    g.FillPath(tailR, pR);
                    g.DrawPath(edgeP, pR);
                }
            }

            // 4. 풍성한 좌우 새틴 리본 고리 + 선명한 메탈 테두리
            using (LinearGradientBrush loopG = new LinearGradientBrush(new RectangleF(cx - 38f, cy - 20f, 76f, 36f), pal.BowLight, pal.BowDark, LinearGradientMode.Vertical))
            using (Pen edgeP = new Pen(pal.RimTrim, 1.25f))
            {
                ColorBlend cb = new ColorBlend();
                cb.Colors = new Color[] { pal.BowLight, pal.BowMain, pal.BowDark };
                cb.Positions = new float[] { 0f, 0.52f, 1f };
                loopG.InterpolationColors = cb;

                using (GraphicsPath lLoop = new GraphicsPath())
                {
                    lLoop.AddBezier(cx - 2, cy - 2, cx - 22, cy - 22, cx - 38, cy - 12, cx - 34, cy + 6);
                    lLoop.AddBezier(cx - 34, cy + 6, cx - 30, cy + 16, cx - 12, cy + 12, cx - 2, cy + 4);
                    lLoop.CloseFigure();
                    g.FillPath(loopG, lLoop);
                    g.DrawPath(edgeP, lLoop);
                }
                using (GraphicsPath rLoop = new GraphicsPath())
                {
                    rLoop.AddBezier(cx + 2, cy - 2, cx + 22, cy - 22, cx + 38, cy - 12, cx + 34, cy + 6);
                    rLoop.AddBezier(cx + 34, cy + 6, cx + 30, cy + 16, cx + 12, cy + 12, cx + 2, cy + 4);
                    rLoop.CloseFigure();
                    g.FillPath(loopG, rLoop);
                    g.DrawPath(edgeP, rLoop);
                }
            }

            // 고리 안쪽 새틴 주름 음영
            using (SolidBrush fold = new SolidBrush(Color.FromArgb(72, 20, 12, 18)))
            {
                g.FillEllipse(fold, cx - 24f, cy - 2.5f, 15f, 7.5f);
                g.FillEllipse(fold, cx + 9f, cy - 2.5f, 15f, 7.5f);
            }

            // 5. 중앙 메달리온 매듭
            using (GraphicsPath kp = new GraphicsPath())
            {
                kp.AddEllipse(cx - 8.5f, cy - 8.5f, 17f, 17f);
                using (PathGradientBrush kg = new PathGradientBrush(kp))
                {
                    kg.CenterPoint = new PointF(cx - 2.2f, cy - 2.5f);
                    kg.CenterColor = pal.BowLight;
                    kg.SurroundColors = new Color[] { pal.BowDark };
                    g.FillPath(kg, kp);
                }
                using (Pen goldRim = new Pen(pal.RimTrim, 1.7f))
                    g.DrawEllipse(goldRim, cx - 8.5f, cy - 8.5f, 17f, 17f);
                using (SolidBrush pearl = new SolidBrush(ColorTranslator.FromHtml("#FFFDF8")))
                    g.FillEllipse(pearl, cx - 3.0f, cy - 3.0f, 6.0f, 6.0f);
            }
        }

        private void DrawFerrisStreetLamp(Graphics g, float x, float baseY, bool lit, double flicker, FerrisPalette pal, float effSnow)
        {
            float topY = baseY - 56f;
            using (Pen postP = new Pen(pal.Pedestal, 2.4f))
            using (Pen hiP = new Pen(pal.RimTrim, 0.9f))
            {
                g.DrawLine(postP, x, baseY, x, topY + 12f);
                g.DrawLine(hiP, x - 0.5f, baseY - 2f, x - 0.5f, topY + 13f);
            }
            using (SolidBrush ped = new SolidBrush(pal.Pedestal))
                g.FillRectangle(ped, x - 5.5f, baseY - 5f, 11f, 5f);

            PointF[] glassPoly = new PointF[]
            {
                new PointF(x - 6f, topY + 3f), new PointF(x + 6f, topY + 3f),
                new PointF(x + 4.5f, topY + 14f), new PointF(x - 4.5f, topY + 14f)
            };
            using (SolidBrush gl = new SolidBrush(Color.FromArgb(lit ? 205 : 85, pal.LampGlow.R, pal.LampGlow.G, pal.LampGlow.B)))
                g.FillPolygon(gl, glassPoly);
            using (Pen fr = new Pen(pal.Pedestal, 1.3f))
            {
                g.DrawPolygon(fr, glassPoly);
                g.DrawPolygon(fr, new PointF[] { new PointF(x - 8f, topY + 3f), new PointF(x, topY - 4f), new PointF(x + 8f, topY + 3f) });
            }
            if (effSnow > 0.01f)
            {
                using (SolidBrush sn = new SolidBrush(Color.FromArgb((int)(220 * (0.45f + effSnow * 0.55f)), 248, 252, 255)))
                    g.FillEllipse(sn, x - 6.5f, topY - 2.5f, 13f, 3.2f * (0.6f + effSnow * 0.6f));
            }
            if (lit)
            {
                float glowR = (float)(16 + flicker * 2.2) * (0.85f + lightBrightness * 0.18f);
                int glowA = Math.Max(0, Math.Min(220, (int)(150 * lightBrightness)));
                using (GraphicsPath gp = new GraphicsPath())
                {
                    gp.AddEllipse(x - glowR, topY + 8.5f - glowR, glowR * 2f, glowR * 2f);
                    using (PathGradientBrush pgb = new PathGradientBrush(gp))
                    {
                        pgb.CenterColor = Color.FromArgb(glowA, pal.LampGlow.R, pal.LampGlow.G, pal.LampGlow.B);
                        pgb.SurroundColors = new Color[] { Color.FromArgb(0, pal.LampGlow.R, pal.LampGlow.G, pal.LampGlow.B) };
                        g.FillEllipse(pgb, x - glowR, topY + 8.5f - glowR, glowR * 2f, glowR * 2f);
                    }
                }
                using (SolidBrush flame = new SolidBrush(Color.FromArgb(245, 255, 252, 232)))
                    g.FillEllipse(flame, x - 2.0f, topY + 4.0f, 4.0f, 6.8f);
            }
        }

        private void DrawFerrisWheelScene(Graphics g)
        {
            const float CX = 160f;
            const float CY = 158f;
            const float R_OUT = 108f;
            const float R_MID = 98f;
            const float R_IN = 56f;
            const int N_SPOKES = 14;
            float effSnow = treeSnowEnabled ? treeSnowLevel : 0f;
            FerrisPalette pal = GetFerrisPalette();

            // 0. 테마별 은은한 야경 후광 (첨부 레퍼런스 분위기)
            using (GraphicsPath auraP = new GraphicsPath())
            {
                auraP.AddEllipse(CX - 122f, CY - 122f, 244f, 244f);
                using (PathGradientBrush ab = new PathGradientBrush(auraP))
                {
                    ab.CenterColor = pal.AuraGlow;
                    ab.SurroundColors = new Color[] { Color.FromArgb(0, pal.AuraGlow.R, pal.AuraGlow.G, pal.AuraGlow.B) };
                    g.FillEllipse(ab, CX - 122f, CY - 122f, 244f, 244f);
                }
            }

            // 1. 바닥 그림자 (고정)
            DrawFloorShadow(g);

            // 2. 뒤쪽 A-프레임 지지대 음영 (고정)
            using (Pen backLeg = new Pen(Color.FromArgb(145, pal.GondolaDark), 4.5f))
            {
                backLeg.StartCap = LineCap.Round; backLeg.EndCap = LineCap.Round;
                g.DrawLine(backLeg, CX - 2f, CY + 4f, 88f, 332f);
                g.DrawLine(backLeg, CX + 2f, CY + 4f, 232f, 332f);
            }

            // 3. 회전하는 대관람차 휠 본체 (Z축 2D 회전 + 전체 테마 색상 연동)
            using (Pen spokeMain = new Pen(pal.Spoke, 2.0f))
            using (Pen trussPen = new Pen(Color.FromArgb(175, pal.Spoke), 1.0f))
            using (Pen rimOuterP = new Pen(pal.RimOuter, 3.8f))
            using (Pen rimTrimP = new Pen(pal.RimTrim, 1.4f))
            {
                for (int i = 0; i < N_SPOKES; i++)
                {
                    double th = wheelAngle + (double)i / N_SPOKES * Math.PI * 2.0;
                    double thNext = wheelAngle + (double)(i + 1) / N_SPOKES * Math.PI * 2.0;
                    float cosT = (float)Math.Cos(th), sinT = (float)Math.Sin(th);
                    float cosN = (float)Math.Cos(thNext), sinN = (float)Math.Sin(thNext);

                    float xOut = CX + cosT * R_OUT, yOut = CY + sinT * R_OUT;
                    float xMid = CX + cosT * R_MID, yMid = CY + sinT * R_MID;
                    float xOutN = CX + cosN * R_OUT, yOutN = CY + sinN * R_OUT;
                    float xMidN = CX + cosN * R_MID, yMidN = CY + sinN * R_MID;

                    g.DrawLine(spokeMain, CX, CY, xOut, yOut);
                    g.DrawLine(trussPen, xMid, yMid, xOutN, yOutN);
                    g.DrawLine(trussPen, xOut, yOut, xMidN, yMidN);
                }

                g.DrawEllipse(spokeMain, CX - R_IN, CY - R_IN, R_IN * 2f, R_IN * 2f);
                g.DrawEllipse(rimTrimP, CX - R_IN + 1.2f, CY - R_IN + 1.2f, (R_IN - 1.2f) * 2f, (R_IN - 1.2f) * 2f);
                g.DrawEllipse(spokeMain, CX - R_MID, CY - R_MID, R_MID * 2f, R_MID * 2f);
                g.DrawEllipse(rimOuterP, CX - R_OUT, CY - R_OUT, R_OUT * 2f, R_OUT * 2f);
                g.DrawEllipse(rimTrimP, CX - R_OUT - 1.5f, CY - R_OUT - 1.5f, (R_OUT + 1.5f) * 2f, (R_OUT + 1.5f) * 2f);
                g.DrawEllipse(rimTrimP, CX - R_OUT + 1.5f, CY - R_OUT + 1.5f, (R_OUT - 1.5f) * 2f, (R_OUT - 1.5f) * 2f);
            }

            // 4. 휠 스포크 & 외곽 림 꼬마전구
            float[] spokeRadii = new float[] { 34f, 56f, 78f, 98f, 108f };
            for (int i = 0; i < N_SPOKES; i++)
            {
                double th = wheelAngle + (double)i / N_SPOKES * Math.PI * 2.0;
                float cosT = (float)Math.Cos(th), sinT = (float)Math.Sin(th);
                for (int rIdx = 0; rIdx < spokeRadii.Length; rIdx++)
                {
                    float r = spokeRadii[rIdx];
                    DrawFerrisBulb(g, CX + cosT * r, CY + sinT * r, i * 5 + rIdx, rIdx == 4 ? 1.0f : 0.78f);
                }
                double thHalf = th + Math.PI / N_SPOKES;
                DrawFerrisBulb(g, CX + (float)Math.Cos(thHalf) * R_OUT, CY + (float)Math.Sin(thHalf) * R_OUT, i * 5 + 3, 0.85f);
            }

            // 5. 앞쪽 고정 A-프레임 지지대 (테마 컬러 채움 + 메탈 테두리) + 유럽풍 아치형 브리지
            using (Pen legBorderP = new Pen(pal.LegBorder, 8.6f))
            using (Pen legFillP = new Pen(pal.LegFill, 5.4f))
            using (Pen legTrim = new Pen(pal.RimTrim, 1.3f))
            {
                legBorderP.StartCap = LineCap.Round; legBorderP.EndCap = LineCap.Round;
                legFillP.StartCap = LineCap.Round; legFillP.EndCap = LineCap.Round;

                g.DrawLine(legBorderP, CX - 3f, CY + 4f, 78f, 336f);
                g.DrawLine(legFillP, CX - 3f, CY + 4f, 78f, 336f);

                g.DrawLine(legBorderP, CX + 3f, CY + 4f, 242f, 336f);
                g.DrawLine(legFillP, CX + 3f, CY + 4f, 242f, 336f);

                using (SolidBrush pedB = new SolidBrush(pal.Pedestal))
                {
                    g.FillRectangle(pedB, 66f, 332f, 24f, 10f);
                    g.FillRectangle(pedB, 230f, 332f, 24f, 10f);
                    g.DrawRectangle(legTrim, 66f, 332f, 24f, 10f);
                    g.DrawRectangle(legTrim, 230f, 332f, 24f, 10f);
                }

                using (GraphicsPath arch = new GraphicsPath())
                {
                    arch.AddBezier(86f, 326f, 122f, 292f, 198f, 292f, 234f, 326f);
                    using (Pen archOuter = new Pen(pal.LegBorder, 8.0f))
                    using (Pen archInner = new Pen(pal.LegFill, 4.8f))
                    {
                        g.DrawPath(archOuter, arch);
                        g.DrawPath(archInner, arch);
                    }
                }
                for (int b = 0; b < 7; b++)
                {
                    float u = (b + 1) / 8f;
                    float bx = 92f + u * 136f;
                    float by = 324f - (float)Math.Sin(u * Math.PI) * 23f;
                    DrawFerrisBulb(g, bx, by - 3f, b * 7 + 2, 0.72f);
                    if (b == 1 || b == 3 || b == 5)
                    {
                        using (SolidBrush ban = new SolidBrush(Color.FromArgb(215, pal.Accent)))
                        {
                            g.FillPolygon(ban, new PointF[]
                            {
                                new PointF(bx - 3.5f, by + 2f), new PointF(bx + 3.5f, by + 2f),
                                new PointF(bx + 3.5f, by + 13f), new PointF(bx, by + 10.5f), new PointF(bx - 3.5f, by + 13f)
                            });
                        }
                    }
                }
                if (effSnow > 0.01f)
                {
                    using (Pen archSnow = new Pen(Color.FromArgb((int)(225 * (0.45f + effSnow * 0.55f)), 248, 252, 255), 2.5f + effSnow * 2.2f))
                    {
                        archSnow.StartCap = LineCap.Round; archSnow.EndCap = LineCap.Round;
                        g.DrawBezier(archSnow, 98f, 315f, 130f, 291f, 190f, 291f, 222f, 315f);
                    }
                }
            }

            // 6. 14개 곤돌라 (중력으로 항상 수직 유지 + 부드러운 진자 흔들림)
            for (int i = 0; i < N_SPOKES; i++)
            {
                double th = wheelAngle + (double)i / N_SPOKES * Math.PI * 2.0;
                float gx = CX + (float)Math.Cos(th) * R_OUT;
                float gy = CY + (float)Math.Sin(th) * R_OUT;
                float sway = (float)(Math.Sin(animPhase * 1.15 + i * 0.9) * (rotateEnabled && rotateSpeed > 0.01f ? 0.045 : 0.012));
                DrawFerrisGondola(g, gx, gy, sway, i, pal, effSnow);
            }

            // 7. 양쪽 빈티지 유럽 가로등
            DrawFerrisStreetLamp(g, 46f, 342f, lanternEnabled, Math.Sin(animPhase * 1.9), pal, effSnow);
            DrawFerrisStreetLamp(g, 274f, 342f, lanternEnabled, Math.Cos(animPhase * 2.2 + 1.1), pal, effSnow);

            // 8. 중앙 허브 대형 새틴 리본 (고정 최전면 시그니처)
            DrawFerrisCenterBow(g, CX, CY, pal);
        }

        private void RenderFrame()
        {
            if (masterStaticTreeLayer == null || frameBuffer == null) return;
            OrnamentTheme theme = themes[currentThemeKey];
            float effSnow = treeSnowEnabled ? treeSnowLevel : 0f;

            using (Graphics g = Graphics.FromImage(frameBuffer))
            {
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.InterpolationMode = InterpolationMode.Bilinear;

                if (currentObjectType == "ferris")
                {
                    g.Clear(Color.Transparent);
                    g.CompositingMode = CompositingMode.SourceOver;
                    g.ScaleTransform(currentScale, currentScale);
                    DrawFerrisWheelScene(g);
                    if (snowEnabled) DrawSnowflakes(g);
                }
                else
                {
                    g.CompositingMode = CompositingMode.SourceCopy;
                    g.DrawImage(masterStaticTreeLayer, new Rectangle(0, 0, curW, curH),
                        new Rectangle(0, 0, masterStaticTreeLayer.Width, masterStaticTreeLayer.Height), GraphicsUnit.Pixel);
                    g.CompositingMode = CompositingMode.SourceOver;
                    g.ScaleTransform(currentScale, currentScale);

                    // 0. 3D 회전하는 실사 전나무 + 고드름 / 유리 오너먼트 / 벨벳 리본 (화분·기둥은 고정)
                    DrawRotatingPineTree(g, rotAngle);
                    DrawCrystalIcicles(g, theme.IcicleColor, rotAngle);
                    DrawRealisticBaubles(g, theme, rotAngle, effSnow);
                    DrawVelvetBows(g, theme, rotAngle);

                    // 1. 5가지 크리스마스 조명 스타일 (360도 3D 회전 + 밝기 조절 반영)
                    for (int i = 0; i < fairyLights.Length; i++)
                    {
                        PointF orig = fairyLights[i];
                        for (int copy = 0; copy < 4; copy++)
                        {
                            float px, py, pz, pScale;
                            if (!ProjectOnCone(orig.X, orig.Y, rotAngle, copy, i, out px, out py, out pz, out pScale)) continue;
                            if (pz < -0.12f) continue;
                            float edgeVis = Math.Min(1f, (pz + 0.12f) / 0.35f);
                            int li = (i + copy * 17) % fairyLights.Length;

                            double wave = 0.5 + 0.5 * Math.Sin(animPhase * lightSpeeds[li] * 12.0 + lightPhases[li]);
                            Color haloColor = Color.FromArgb(255, 224, 145);
                            Color outerColor = Color.FromArgb(255, 175, 65);
                            Color coreColor = Color.FromArgb(255, 253, 238);
                            float haloR = (float)(4.5 + wave * 3.8);
                            int alpha = (int)(70 + wave * 125);
                            int coreAlpha = (int)(170 + wave * 85);
                            bool drawStarFlare = false;

                            if (currentLightStyle == "multicolor")
                            {
                                int shift = (int)(animPhase * 0.45);
                                Color mc = multiHaloColors[(li + shift) % multiHaloColors.Length];
                                wave = 0.5 + 0.5 * Math.Sin(animPhase * 1.45 + li * 1.15);
                                haloColor = mc;
                                outerColor = mc;
                                coreColor = Color.FromArgb(255, Math.Min(255, mc.R + 125), Math.Min(255, mc.G + 125), Math.Min(255, mc.B + 125));
                                haloR = (float)(4.8 + wave * 4.4);
                                alpha = (int)(75 + wave * 140);
                                coreAlpha = (int)(175 + wave * 80);
                            }
                            else if (currentLightStyle == "aurora")
                            {
                                double hue = (py * 1.45 - animPhase * 42.0 + px * 0.35);
                                Color ac = HsvToColor(hue, 0.78, 1.0);
                                wave = 0.55 + 0.45 * Math.Sin(animPhase * 1.15 - py * 0.035);
                                haloColor = ac;
                                outerColor = ac;
                                coreColor = Color.FromArgb(255, Math.Min(255, ac.R + 135), Math.Min(255, ac.G + 135), Math.Min(255, ac.B + 135));
                                haloR = (float)(5.0 + wave * 4.2);
                                alpha = (int)(85 + wave * 130);
                                coreAlpha = (int)(180 + wave * 75);
                            }
                            else if (currentLightStyle == "candle")
                            {
                                wave = 0.5 + 0.5 * Math.Sin(animPhase * 0.78 + py * 0.012);
                                haloColor = Color.FromArgb(255, 198, 102);
                                outerColor = Color.FromArgb(255, 145, 40);
                                coreColor = Color.FromArgb(255, 246, 208);
                                haloR = (float)(5.2 + wave * 4.5);
                                alpha = (int)(65 + wave * 130);
                                coreAlpha = (int)(155 + wave * 95);
                            }
                            else if (currentLightStyle == "twinkle")
                            {
                                double raw = 0.5 + 0.5 * Math.Sin(animPhase * lightSpeeds[li] * 17.0 + lightPhases[li]);
                                double sharp = Math.Pow(raw, 2.8);
                                haloColor = Color.FromArgb(215, 242, 255);
                                outerColor = Color.FromArgb(145, 205, 255);
                                coreColor = Color.FromArgb(255, 255, 255);
                                haloR = (float)(3.6 + sharp * 6.0);
                                alpha = (int)(45 + sharp * 185);
                                coreAlpha = (int)(120 + sharp * 135);
                                drawStarFlare = (sharp > 0.58);
                            }

                            haloR *= (0.78f + lightBrightness * 0.25f) * pScale;
                            alpha = Math.Max(0, Math.Min(255, (int)(alpha * lightBrightness * edgeVis)));
                            coreAlpha = Math.Max(0, Math.Min(255, (int)(coreAlpha * Math.Min(1.25f, lightBrightness) * edgeVis)));

                            using (GraphicsPath gp = new GraphicsPath())
                            {
                                gp.AddEllipse(px - haloR, py - haloR, haloR * 2, haloR * 2);
                                using (PathGradientBrush pgb = new PathGradientBrush(gp))
                                {
                                    pgb.CenterColor = Color.FromArgb(alpha, haloColor.R, haloColor.G, haloColor.B);
                                    pgb.SurroundColors = new Color[] { Color.FromArgb(0, outerColor.R, outerColor.G, outerColor.B) };
                                    g.FillEllipse(pgb, px - haloR, py - haloR, haloR * 2, haloR * 2);
                                }
                            }

                            using (SolidBrush core = new SolidBrush(Color.FromArgb(coreAlpha, coreColor.R, coreColor.G, coreColor.B)))
                            {
                                float cr = 1.5f * pScale;
                                g.FillEllipse(core, px - cr, py - cr, cr * 2f, cr * 2f);
                            }

                            if (drawStarFlare && lightBrightness > 0.45f && edgeVis > 0.5f)
                            {
                                int fa = Math.Min(255, (int)(180 * lightBrightness * edgeVis));
                                using (Pen flarePen = new Pen(Color.FromArgb(fa, 255, 255, 255), 0.9f))
                                {
                                    g.DrawLine(flarePen, px - 5.2f, py, px + 5.2f, py);
                                    g.DrawLine(flarePen, px, py - 5.2f, px, py + 5.2f);
                                }
                            }
                        }
                    }

                    // 1.5 앞쪽 소품 (선물 상자 + 캔들 랜턴 + 소품 눈 — 절대 가려지지 않도록 최전면 배치)
                    if (masterFrontPropsLayer != null)
                    {
                        g.DrawImage(masterFrontPropsLayer, new RectangleF(0f, 0f, BASE_W, BASE_H));
                    }

                    // 2. 양쪽 캔들 랜턴 촛불 일렁임
                    if (lanternEnabled)
                    {
                        DrawCandleFlameGlow(g, 51, 300, Math.Sin(animPhase * 1.9));
                        DrawCandleFlameGlow(g, 269, 302, Math.Cos(animPhase * 2.2 + 1.1));
                    }

                    // 3. 눈 내리는 환경 효과
                    if (snowEnabled)
                    {
                        DrawSnowflakes(g);
                    }
                }
            }

            ApplyLayeredBitmap(frameBuffer);
        }

        private void DrawSnowflakes(Graphics g)
        {
            int activeCount = Math.Max(4, (int)Math.Round(snowflakes.Length * snowAmount));
            if (currentEffectStyle == "bubble") activeCount = Math.Max(4, (int)Math.Round(activeCount * 0.52f));
            else if (currentEffectStyle == "cherry") activeCount = Math.Max(4, (int)Math.Round(activeCount * 0.78f));
            else if (currentEffectStyle == "meteor") activeCount = Math.Max(3, (int)Math.Round(activeCount * 0.24f));

            // 유성우 배경용 미세 반짝임 별빛
            if (currentEffectStyle == "meteor")
            {
                for (int si = 0; si < 18; si++)
                {
                    float sx = 24f + ((si * 67 + 19) % (BASE_W - 48));
                    float sy = 18f + ((si * 43 + 11) % 210);
                    double tw = 0.25 + 0.75 * Math.Pow(0.5 + 0.5 * Math.Sin(animPhase * (1.2 + (si % 4) * 0.35) + si * 1.7), 2.0);
                    int sa = (int)(tw * 165 * Math.Min(1.2f, lightBrightness));
                    if (sa < 12) continue;
                    using (SolidBrush sb = new SolidBrush(Color.FromArgb(Math.Min(255, sa), 235, 245, 255)))
                        g.FillEllipse(sb, sx - 1.0f, sy - 1.0f, 2.0f, 2.0f);
                }
            }

            for (int i = 0; i < activeCount; i++)
            {
                Snowflake s = snowflakes[i];
                float drawX = (currentEffectStyle == "meteor") ? s.X : (s.X + (float)Math.Sin(animPhase * s.SwayFreq + s.Phase) * s.SwayAmp);
                float drawY = s.Y;

                float edgeFade = 1.0f;
                if (drawY < 32f) edgeFade = Math.Min(edgeFade, drawY / 32f);
                if (drawY > BASE_H - 36f) edgeFade = Math.Min(edgeFade, (BASE_H - drawY) / 36f);
                if (drawX < 24f) edgeFade = Math.Min(edgeFade, drawX / 24f);
                if (drawX > BASE_W - 24f) edgeFade = Math.Min(edgeFade, (BASE_W - drawX) / 24f);
                if (edgeFade <= 0.03f) continue;

                if (currentEffectStyle == "meteor")
                {
                    // 유성우: 꼬리가 길게 뻗는 빛나는 별똥별 + 십자 별빛 플레어
                    float len = 24f + s.R * 13f;
                    float tailX = drawX + len * 0.82f;
                    float tailY = drawY - len * 0.57f;
                    float vis = s.Alpha * edgeFade;
                    int headA = Math.Min(255, (int)(vis * 245));
                    if (headA <= 10) continue;

                    Color tailCol = (i % 3 == 0) ? Color.FromArgb(headA, 255, 232, 178) : Color.FromArgb(headA, 198, 228, 255);
                    using (LinearGradientBrush tb = new LinearGradientBrush(
                        new PointF(drawX, drawY), new PointF(tailX, tailY),
                        tailCol, Color.FromArgb(0, tailCol.R, tailCol.G, tailCol.B)))
                    using (Pen tailP = new Pen(tb, 1.35f + s.R * 0.35f))
                    {
                        tailP.StartCap = LineCap.Round; tailP.EndCap = LineCap.Round;
                        g.DrawLine(tailP, drawX, drawY, tailX, tailY);
                    }
                    float hr = 2.6f + s.R * 0.7f;
                    using (SolidBrush halo = new SolidBrush(Color.FromArgb(headA / 3, tailCol.R, tailCol.G, tailCol.B)))
                    using (SolidBrush core = new SolidBrush(Color.FromArgb(headA, 255, 255, 255)))
                    using (Pen flare = new Pen(Color.FromArgb((int)(headA * 0.75f), 255, 255, 255), 0.8f))
                    {
                        g.FillEllipse(halo, drawX - hr, drawY - hr, hr * 2f, hr * 2f);
                        g.FillEllipse(core, drawX - 1.5f, drawY - 1.5f, 3.0f, 3.0f);
                        g.DrawLine(flare, drawX - 4.8f, drawY, drawX + 4.8f, drawY);
                        g.DrawLine(flare, drawX, drawY - 4.8f, drawX, drawY + 4.8f);
                    }
                }
                else if (currentEffectStyle == "cherry")
                {
                    // 벚꽃 비: 3D 팔랑이며 떨어지는 연분홍 꽃잎
                    int a = (int)(s.Alpha * edgeFade * 235);
                    if (a <= 6) continue;
                    float sz = 2.6f + s.R * 1.45f;
                    float rotDeg = (float)((animPhase * 42.0 * s.SwayFreq + s.Phase * 57.3) % 360.0);
                    float flip = 0.42f + 0.58f * Math.Abs((float)Math.Cos(animPhase * 1.35 + s.Phase));

                    GraphicsState st = g.Save();
                    g.TranslateTransform(drawX, drawY);
                    g.RotateTransform(rotDeg);
                    g.ScaleTransform(flip, 1.0f);

                    using (GraphicsPath petal = new GraphicsPath())
                    {
                        petal.AddBezier(0f, -sz, sz * 0.85f, -sz * 0.55f, sz * 0.75f, sz * 0.55f, 0f, sz);
                        petal.AddBezier(0f, sz, -sz * 0.75f, sz * 0.55f, -sz * 0.85f, -sz * 0.55f, 0f, -sz);
                        Color c1 = (i % 2 == 0) ? Color.FromArgb(a, 255, 224, 236) : Color.FromArgb(a, 255, 206, 225);
                        Color c2 = (i % 2 == 0) ? Color.FromArgb(a, 255, 166, 198) : Color.FromArgb(a, 246, 152, 188);
                        using (LinearGradientBrush pb = new LinearGradientBrush(new RectangleF(-sz, -sz, sz * 2f, sz * 2f), c1, c2, LinearGradientMode.Vertical))
                            g.FillPath(pb, petal);
                    }
                    g.Restore(st);
                }
                else if (currentEffectStyle == "bubble")
                {
                    // 비누방울: 무지개빛 영롱한 테두리와 반사광을 가진 투명 방울
                    float br = 3.2f + s.R * 2.1f;
                    float vis = s.Alpha * edgeFade;
                    if (vis <= 0.04f) continue;
                    Color irid = HsvToColor((animPhase * 36.0 + i * 47.0) % 360.0, 0.55, 1.0);
                    Color irid2 = HsvToColor((animPhase * 36.0 + i * 47.0 + 135.0) % 360.0, 0.55, 1.0);

                    using (SolidBrush bodyB = new SolidBrush(Color.FromArgb((int)(vis * 34), irid.R, irid.G, irid.B)))
                    using (Pen rimP = new Pen(Color.FromArgb((int)(vis * 165), irid.R, irid.G, irid.B), 1.05f))
                    using (Pen arcP = new Pen(Color.FromArgb((int)(vis * 145), irid2.R, irid2.G, irid2.B), 0.9f))
                    using (SolidBrush hiB = new SolidBrush(Color.FromArgb((int)(vis * 230), 255, 255, 255)))
                    {
                        g.FillEllipse(bodyB, drawX - br, drawY - br, br * 2f, br * 2f);
                        g.DrawEllipse(rimP, drawX - br, drawY - br, br * 2f, br * 2f);
                        g.DrawArc(arcP, drawX - br * 0.85f, drawY - br * 0.85f, br * 1.7f, br * 1.7f, 20f, 110f);
                        g.FillEllipse(hiB, drawX - br * 0.52f, drawY - br * 0.55f, br * 0.36f, br * 0.24f);
                    }
                }
                else
                {
                    int haloA = (int)(s.Alpha * edgeFade * 90);
                    int coreA = (int)(s.Alpha * edgeFade * 225);
                    if (coreA <= 4) continue;

                    float hr = s.R * 1.85f;
                    using (SolidBrush halo = new SolidBrush(Color.FromArgb(haloA, 225, 240, 255)))
                    using (SolidBrush core = new SolidBrush(Color.FromArgb(coreA, 255, 255, 255)))
                    {
                        g.FillEllipse(halo, drawX - hr, drawY - hr, hr * 2f, hr * 2f);
                        g.FillEllipse(core, drawX - s.R, drawY - s.R, s.R * 2f, s.R * 2f);
                    }
                }
            }
        }

        private void DrawCandleFlameGlow(Graphics g, float x, float y, double flicker)
        {
            float glowR = (float)(16 + flicker * 2.2) * (0.85f + lightBrightness * 0.18f);
            int glowA = Math.Max(0, Math.Min(220, (int)(145 * lightBrightness)));
            using (GraphicsPath gp = new GraphicsPath())
            {
                gp.AddEllipse(x - glowR, y - glowR, glowR * 2, glowR * 2);
                using (PathGradientBrush pgb = new PathGradientBrush(gp))
                {
                    pgb.CenterColor = Color.FromArgb(glowA, 255, 198, 92);
                    pgb.SurroundColors = new Color[] { Color.FromArgb(0, 255, 140, 30) };
                    g.FillEllipse(pgb, x - glowR, y - glowR, glowR * 2, glowR * 2);
                }
            }
            using (SolidBrush flame = new SolidBrush(Color.FromArgb(245, 255, 248, 210)))
            {
                g.FillEllipse(flame, x - 2.2f, y - 5.2f, 4.4f, 7.5f);
            }
        }

        private void ApplyLayeredBitmap(Bitmap bitmap)
        {
            IntPtr screenDc = GetDC(IntPtr.Zero);
            IntPtr memDc = CreateCompatibleDC(screenDc);
            IntPtr hBitmap = IntPtr.Zero;
            IntPtr oldBitmap = IntPtr.Zero;

            try
            {
                hBitmap = bitmap.GetHbitmap(Color.FromArgb(0));
                oldBitmap = SelectObject(memDc, hBitmap);

                SIZE size = new SIZE { cx = bitmap.Width, cy = bitmap.Height };
                POINT pointSource = new POINT { x = 0, y = 0 };
                POINT topPos = new POINT { x = this.Left, y = this.Top };
                BLENDFUNCTION blend = new BLENDFUNCTION
                {
                    BlendOp = AC_SRC_OVER,
                    BlendFlags = 0,
                    SourceConstantAlpha = 255,
                    AlphaFormat = AC_SRC_ALPHA
                };

                UpdateLayeredWindow(this.Handle, screenDc, ref topPos, ref size, memDc, ref pointSource, 0, ref blend, ULW_ALPHA);
            }
            finally
            {
                ReleaseDC(IntPtr.Zero, screenDc);
                if (hBitmap != IntPtr.Zero)
                {
                    SelectObject(memDc, oldBitmap);
                    DeleteObject(hBitmap);
                }
                DeleteDC(memDc);
            }
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                animTimer.Stop();
                animTimer.Dispose();
                if (settingsForm != null && !settingsForm.IsDisposed) settingsForm.Dispose();
                DisposeBoughSprites();
                if (masterStaticTreeLayer != null) masterStaticTreeLayer.Dispose();
                if (masterFrontPropsLayer != null) masterFrontPropsLayer.Dispose();
                if (frameBuffer != null) frameBuffer.Dispose();
            }
            base.Dispose(disposing);
        }

        [STAThread]
        public static void Main()
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new TreeWidgetForm());
        }
    }
}
'@

# 자동 업데이트 모드(DESKTOP_WIDGET_AUTOUPDATE=1): 설치 GUI 없이 조용히 최신 버전으로 교체 후 재실행
if ($env:DESKTOP_WIDGET_AUTOUPDATE -eq "1") {
    try {
        Get-Process -Name "DesktopTreeV2" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 450
        if (-not (Test-Path $InstallDir)) { New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null }
        if (Test-Path $ExePath) { Remove-Item $ExePath -Force }
        Add-Type -TypeDefinition $CSharpSource `
                 -OutputAssembly $ExePath `
                 -OutputType WindowsApplication `
                 -ReferencedAssemblies "System.Windows.Forms", "System.Drawing"
        Start-Process -FilePath $ExePath
        [System.Windows.Forms.MessageBox]::Show(
            "최신 버전으로 업데이트가 완료되어 다시 실행되었습니다!`n(기존 설정은 그대로 유지됩니다)",
            "업데이트 완료",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Information
        ) | Out-Null
    } catch {
        [System.Windows.Forms.MessageBox]::Show(
            "자동 업데이트 중 오류가 발생했습니다:`n$($_.Exception.Message)",
            "업데이트 오류",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        ) | Out-Null
    }
    exit
}

# 설치 프로그램 GUI 창 생성 (다크 네이비 & 골드 테마 v2)
$form = New-Object System.Windows.Forms.Form
$form.Text = "실사 바탕화면 위젯 v2 설치 (트리 · 대관람차)"
$form.Size = New-Object System.Drawing.Size(448, 316)
$form.StartPosition = "CenterScreen"
$form.FormBorderStyle = "FixedDialog"
$form.MaximizeBox = $false
$form.MinimizeBox = $false
$form.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0B1019")
$form.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#E6EDF7")
$form.Font = New-Object System.Drawing.Font("맑은 고딕", 9.5)

$titleLabel = New-Object System.Windows.Forms.Label
$titleLabel.Text = "실사 바탕화면 위젯 v2 설치"
$titleLabel.Font = New-Object System.Drawing.Font("맑은 고딕", 13, [System.Drawing.FontStyle]::Bold)
$titleLabel.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#ECC770")
$titleLabel.Location = New-Object System.Drawing.Point(24, 20)
$titleLabel.AutoSize = $true
$form.Controls.Add($titleLabel)

$descLabel = New-Object System.Windows.Forms.Label
$descLabel.Text = "크리스마스 트리 & 로맨틱 대관람차 바탕화면 위젯(v2)을 설치합니다.`n실행 후 더블클릭 또는 우클릭 → [설정 열기]에서 오브젝트와 모든 옵션을 바꿀 수 있습니다."
$descLabel.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#9AA8BE")
$descLabel.Location = New-Object System.Drawing.Point(24, 56)
$descLabel.Size = New-Object System.Drawing.Size(398, 46)
$form.Controls.Add($descLabel)

$chkDesktop = New-Object System.Windows.Forms.CheckBox
$chkDesktop.Text = "바탕화면에 바로가기 만들기"
$chkDesktop.Checked = $true
$chkDesktop.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#DCE4F0")
$chkDesktop.Location = New-Object System.Drawing.Point(28, 118)
$chkDesktop.AutoSize = $true
$form.Controls.Add($chkDesktop)

$chkStartup = New-Object System.Windows.Forms.CheckBox
$chkStartup.Text = "Windows 시작 시 자동으로 실행하기"
$chkStartup.Checked = $true
$chkStartup.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#DCE4F0")
$chkStartup.Location = New-Object System.Drawing.Point(28, 148)
$chkStartup.AutoSize = $true
$form.Controls.Add($chkStartup)

$statusLabel = New-Object System.Windows.Forms.Label
$statusLabel.Text = "준비됨 (다크 골드 설정 UI · 부드러운 휠 확대/축소 지원)"
$statusLabel.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#7B899F")
$statusLabel.Location = New-Object System.Drawing.Point(26, 188)
$statusLabel.Size = New-Object System.Drawing.Size(390, 22)
$form.Controls.Add($statusLabel)

$btnInstall = New-Object System.Windows.Forms.Button
$btnInstall.Text = "설치 및 실행"
$btnInstall.Size = New-Object System.Drawing.Size(148, 38)
$btnInstall.Location = New-Object System.Drawing.Point(26, 220)
$btnInstall.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#CFA044")
$btnInstall.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#0B1019")
$btnInstall.Font = New-Object System.Drawing.Font("맑은 고딕", 9.5, [System.Drawing.FontStyle]::Bold)
$btnInstall.FlatStyle = "Flat"
$btnInstall.FlatAppearance.BorderSize = 0
$form.Controls.Add($btnInstall)

$btnUninstall = New-Object System.Windows.Forms.Button
$btnUninstall.Text = "제거"
$btnUninstall.Size = New-Object System.Drawing.Size(108, 38)
$btnUninstall.Location = New-Object System.Drawing.Point(184, 220)
$btnUninstall.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#161F30")
$btnUninstall.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#DCE4F0")
$btnUninstall.FlatStyle = "Flat"
$btnUninstall.FlatAppearance.BorderColor = [System.Drawing.ColorTranslator]::FromHtml("#334157")
$form.Controls.Add($btnUninstall)

$btnClose = New-Object System.Windows.Forms.Button
$btnClose.Text = "닫기"
$btnClose.Size = New-Object System.Drawing.Size(102, 38)
$btnClose.Location = New-Object System.Drawing.Point(302, 220)
$btnClose.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#161F30")
$btnClose.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#DCE4F0")
$btnClose.FlatStyle = "Flat"
$btnClose.FlatAppearance.BorderColor = [System.Drawing.ColorTranslator]::FromHtml("#334157")
$btnClose.Add_Click({ $form.Close() })
$form.Controls.Add($btnClose)

$btnInstall.Add_Click({
    try {
        $btnInstall.Enabled = $false
        $btnUninstall.Enabled = $false
        $statusLabel.Text = "실행 파일을 생성하는 중입니다..."
        $form.Refresh()

        Get-Process -Name "DesktopTreeV2" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 350

        if (-not (Test-Path $InstallDir)) {
            New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
        }

        if (Test-Path $ExePath) {
            Remove-Item $ExePath -Force
        }

        Add-Type -TypeDefinition $CSharpSource `
                 -OutputAssembly $ExePath `
                 -OutputType WindowsApplication `
                 -ReferencedAssemblies "System.Windows.Forms", "System.Drawing"

        if ($chkDesktop.Checked) {
            $wsh = New-Object -ComObject WScript.Shell
            $sc = $wsh.CreateShortcut($ShortcutPath)
            $sc.TargetPath = $ExePath
            $sc.WorkingDirectory = $InstallDir
            $sc.Description = "바탕화면 트리 위젯"
            $sc.Save()
        } elseif (Test-Path $ShortcutPath) {
            Remove-Item $ShortcutPath -Force -ErrorAction SilentlyContinue
        }

        if ($chkStartup.Checked) {
            Set-ItemProperty -Path $RegRunPath -Name $AppName -Value "`"$ExePath`""
        } else {
            Remove-ItemProperty -Path $RegRunPath -Name $AppName -ErrorAction SilentlyContinue
        }

        Start-Process -FilePath $ExePath
        $statusLabel.Text = "설치 및 실행이 완료되었습니다!"
        [System.Windows.Forms.MessageBox]::Show(
            "바탕화면 트리 위젯 설치가 완료되어 실행되었습니다!`n`n- 왼쪽 드래그: 위치 이동`n- 마우스 휠: 트리 위에서 부드럽게 확대·축소 (60%~160%)`n- 더블클릭 또는 우클릭 → [설정 열기]: 크기·밝기·눈·속도·색상·조명 설정",
            "설치 완료",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Information
        ) | Out-Null
        $form.Close()
    }
    catch {
        $statusLabel.Text = "설치 중 오류가 발생했습니다."
        [System.Windows.Forms.MessageBox]::Show(
            "설치 중 오류가 발생했습니다:`n$($_.Exception.Message)",
            "오류",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        ) | Out-Null
        $btnInstall.Enabled = $true
        $btnUninstall.Enabled = $true
    }
})

$btnUninstall.Add_Click({
    try {
        $statusLabel.Text = "위젯을 제거하는 중입니다..."
        $form.Refresh()

        Get-Process -Name "DesktopTreeV2" -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 350

        if (Test-Path $ShortcutPath) {
            Remove-Item $ShortcutPath -Force -ErrorAction SilentlyContinue
        }

        Remove-ItemProperty -Path $RegRunPath -Name $AppName -ErrorAction SilentlyContinue

        if (Test-Path $InstallDir) {
            Remove-Item $InstallDir -Recurse -Force -ErrorAction SilentlyContinue
        }

        $statusLabel.Text = "제거가 완료되었습니다."
        [System.Windows.Forms.MessageBox]::Show(
            "바탕화면 트리 위젯이 깔끔하게 제거되었습니다.",
            "제거 완료",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Information
        ) | Out-Null
    }
    catch {
        $statusLabel.Text = "제거 중 오류가 발생했습니다."
        [System.Windows.Forms.MessageBox]::Show(
            "제거 중 오류가 발생했습니다:`n$($_.Exception.Message)",
            "오류",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        ) | Out-Null
    }
})

[void]$form.ShowDialog()
