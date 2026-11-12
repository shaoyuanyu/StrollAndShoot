/**
 * 尼康云创登录视图。
 *
 * 两种真实登录方式（账号密码 / 手机短信验证码）+ 调试包的离线演示。
 * 页面只负责输入与倒计时，网络、cookie、token 全部交给 NikonCloudService。
 */
import { NikonCloudService } from '../services/NikonCloudService';
import { FontSize, ControlHeight, Radius, pillRadius } from '../utils/UiTokens';

const LOGIN_METHOD_OPTIONS: SelectOption[] = [
  { value: $r('app.string.nikon_cloud_login_password') },
  { value: $r('app.string.nikon_cloud_login_sms') }
];

@ComponentV2
export struct NikonCloudLoginView {
  @Param svc: NikonCloudService = NikonCloudService.getInstance();
  @Local modeIndex: number = 0;
  @Local username: string = '';
  @Local password: string = '';
  @Local phone: string = '';
  @Local code: string = '';
  @Local countdown: number = 0;
  private timerId: number = -1;

  aboutToDisappear(): void {
    this.stopCountdown();
  }

  private loginMethodLabel(): ResourceStr {
    return this.modeIndex === 1
      ? $r('app.string.nikon_cloud_login_sms')
      : $r('app.string.nikon_cloud_login_password');
  }

  private toast(message: ResourceStr): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 2500 });
    } catch (_e) {
      // ignore
    }
  }

  private stopCountdown(): void {
    if (this.timerId !== -1) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  private startCountdown(): void {
    this.stopCountdown();
    this.countdown = 60;
    this.timerId = setInterval(() => {
      if (this.countdown <= 1) {
        this.countdown = 0;
        this.stopCountdown();
        return;
      }
      this.countdown -= 1;
    }, 1000);
  }

  private async onSendCode(): Promise<void> {
    if (this.countdown > 0 || this.svc.authBusy) return;
    const ok = await this.svc.sendSmsCode(this.phone.trim());
    if (ok) {
      this.startCountdown();
      this.toast($r('app.string.nikon_cloud_code_sent'));
    }
  }

  private async onLogin(): Promise<void> {
    if (this.svc.authBusy) return;
    if (this.modeIndex === 1) {
      await this.svc.loginWithSms(this.phone.trim(), this.code.trim());
    } else {
      await this.svc.loginWithPassword(this.username.trim(), this.password);
    }
  }

  private async onEnterDemo(): Promise<void> {
    await this.svc.enterDemo();
  }

  private onMockToggle(on: boolean): void {
    this.svc.setMockMode(on);
    if (!on) {
      this.countdown = 0;
      this.stopCountdown();
    }
  }

  @Builder
  HeroBanner() {
    Stack({ alignContent: Alignment.BottomStart }) {
      Column({ space: 4 }) {
        Text('Nikon Imaging Cloud')
          .fontSize(FontSize.Title)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
        Text($r('app.string.nikon_cloud_login_hero_sub'))
          .fontSize(FontSize.Caption)
          .fontColor('#E8F0F3')
      }
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 18, right: 18, bottom: 18 })
    }
    .width('100%').height(140)
    .borderRadius(Radius.Card)
    .clip(true)
    .linearGradient({
      angle: 120,
      colors: [
        ['#0B2238', 0.0],
        ['#155E6B', 0.58],
        ['#D9A441', 1.0]
      ]
    })
  }

  @Builder
  DemoCard() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Text($r('app.string.nikon_cloud_mock_badge'))
          .fontSize(FontSize.Micro)
          .fontColor($r('app.color.primary'))
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor($r('app.color.primary_soft'))
          .borderRadius(Radius.Chip)
        Text($r('app.string.nikon_cloud_mock_title'))
          .fontSize(FontSize.CardTitle)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text($r('app.string.nikon_cloud_mock_desc'))
        .fontSize(FontSize.Body)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')

      Button($r('app.string.nikon_cloud_enter_demo'))
        .width('100%')
        .height(ControlHeight.Bar)
        .fontSize(FontSize.Body)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_on_primary'))
        .backgroundColor($r('app.color.primary'))
        .borderRadius(pillRadius(ControlHeight.Bar))
        .enabled(!this.svc.authBusy)
        .onClick(() => { this.onEnterDemo(); })

      Text($r('app.string.nikon_cloud_offline_hint'))
        .fontSize(FontSize.Caption)
        .fontColor($r('app.color.text_tertiary'))
        .width('100%')
    }
    .width('100%')
    .padding(16)
    .backgroundColor($r('app.color.bg_surface'))
    .borderRadius(Radius.Card)
    .border({ width: 1, color: $r('app.color.card_border') })
  }

  @Builder
  LoginForm() {
    Column({ space: 12 }) {
      Text($r('app.string.nikon_cloud_login_title'))
        .fontSize(FontSize.PageTitle)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
      Text($r('app.string.nikon_cloud_login_subtitle'))
        .fontSize(FontSize.Caption)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')

      Select(LOGIN_METHOD_OPTIONS)
        .selected(this.modeIndex)
        .value(this.loginMethodLabel())
        .font({ size: FontSize.Body, weight: FontWeight.Medium })
        .fontColor($r('app.color.text_primary'))
        .selectedOptionFont({ size: FontSize.Body, weight: FontWeight.Medium })
        .selectedOptionFontColor($r('app.color.primary'))
        .optionFont({ size: FontSize.Body })
        .height(ControlHeight.Pill)
        .borderRadius(pillRadius(ControlHeight.Pill))
        .onSelect((index: number) => {
          this.modeIndex = index;
          this.svc.loginError = '';
        })

      if (this.modeIndex === 0) {
        TextInput({ placeholder: $r('app.string.nikon_cloud_account_hint'), text: this.username })
          .height(52)
          .fontSize(FontSize.Body)
          .fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_tertiary'))
          .backgroundColor($r('app.color.bg_page'))
          .borderRadius(Radius.Chip)
          .padding({ left: 14, right: 14 })
          .onChange((value: string) => { this.username = value; })

        TextInput({ placeholder: $r('app.string.nikon_cloud_password_hint'), text: this.password })
          .type(InputType.Password)
          .showPasswordIcon(true)
          .height(52)
          .fontSize(FontSize.Body)
          .fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_tertiary'))
          .backgroundColor($r('app.color.bg_page'))
          .borderRadius(Radius.Chip)
          .padding({ left: 14, right: 14 })
          .onChange((value: string) => { this.password = value; })
      } else {
        TextInput({ placeholder: $r('app.string.nikon_cloud_phone_hint'), text: this.phone })
          .type(InputType.PhoneNumber)
          .maxLength(11)
          .height(52)
          .fontSize(FontSize.Body)
          .fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_tertiary'))
          .backgroundColor($r('app.color.bg_page'))
          .borderRadius(Radius.Chip)
          .padding({ left: 14, right: 14 })
          .onChange((value: string) => { this.phone = value; })

        Row({ space: 8 }) {
          TextInput({ placeholder: $r('app.string.nikon_cloud_code_hint'), text: this.code })
            .type(InputType.Number)
            .maxLength(6)
            .height(52)
            .layoutWeight(1)
            .fontSize(FontSize.Body)
            .fontColor($r('app.color.text_primary'))
            .placeholderColor($r('app.color.text_tertiary'))
            .backgroundColor($r('app.color.bg_page'))
            .borderRadius(Radius.Chip)
            .padding({ left: 14, right: 14 })
            .onChange((value: string) => { this.code = value; })

          Button(this.countdown > 0
            ? $r('app.string.nikon_cloud_resend_code', this.countdown)
            : $r('app.string.nikon_cloud_send_code'))
            .width(104)
            .height(52)
            .fontSize(FontSize.Caption)
            .fontColor($r('app.color.primary'))
            .backgroundColor($r('app.color.primary_soft'))
            .borderRadius(Radius.Chip)
            .enabled(this.countdown === 0 && !this.svc.authBusy)
            .onClick(() => { this.onSendCode(); })
        }
        .width('100%')
      }

      if (this.svc.loginError !== '') {
        Text(this.svc.loginError)
          .fontSize(FontSize.Caption)
          .fontColor($r('app.color.status_error'))
          .width('100%')
      }

      Button() {
        Row({ space: 8 }) {
          if (this.svc.authBusy) {
            LoadingProgress()
              .width(18).height(18)
              .color($r('app.color.text_on_primary'))
          }
          Text(this.svc.authBusy
            ? $r('app.string.nikon_cloud_logging_in')
            : $r('app.string.nikon_cloud_login_button'))
            .fontSize(FontSize.Body)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_on_primary'))
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .height(ControlHeight.Bar)
      .backgroundColor($r('app.color.primary'))
      .borderRadius(pillRadius(ControlHeight.Bar))
      .enabled(!this.svc.authBusy)
      .onClick(() => { this.onLogin(); })
    }
    .width('100%')
    .padding(16)
    .backgroundColor($r('app.color.bg_surface'))
    .borderRadius(Radius.Card)
    .border({ width: 1, color: $r('app.color.card_border') })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  MockSwitch() {
    Row({ space: 12 }) {
      Column({ space: 3 }) {
        Text($r('app.string.nikon_cloud_mock_mode'))
          .fontSize(FontSize.CardTitle)
          .fontColor($r('app.color.text_primary'))
          .alignSelf(ItemAlign.Start)
        Text($r('app.string.nikon_cloud_mock_mode_desc'))
          .fontSize(FontSize.Caption)
          .fontColor($r('app.color.text_tertiary'))
          .alignSelf(ItemAlign.Start)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Toggle({ type: ToggleType.Switch, isOn: this.svc.mockMode })
        .onChange((on: boolean) => { this.onMockToggle(on); })
    }
    .width('100%')
    .padding(16)
    .backgroundColor($r('app.color.bg_surface'))
    .borderRadius(Radius.Card)
    .border({ width: 1, color: $r('app.color.card_border') })
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        this.HeroBanner()

        if (this.svc.mockMode) {
          this.DemoCard()
        } else {
          this.LoginForm()
        }

        this.MockSwitch()
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 96 })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .align(Alignment.Top)
  }
}
