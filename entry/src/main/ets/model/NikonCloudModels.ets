/**
 * 尼康云创（Nikon Imaging Cloud）数据模型。
 *
 * 这里只放 UI 与 service 共用的结构；API 原始响应在 NikonCloudService 内部
 * 用可选字段接口接收，避免界面层依赖服务端的 snake_case 字段。
 */

/** 登录后的账号信息。 */
export interface NikonCloudUser {
  guid: string;
  displayName: string;
  email: string;
  countryCode: string;
  languageCode: string;
  /** 手机号登录时服务端可能不回 email，用手机号补一个展示名。 */
  phone: string;
  /** true 表示这是内置示例账号，不连接尼康服务器。 */
  demo: boolean;
}

/** 详情里的一个「名称 / 值」条目，用于优化校准、色彩调整与拍摄设置。 */
export interface NikonRecipeSetting {
  label: string;
  value: string;
}

/** 色彩方案卡片/详情共用的展示模型。 */
export interface NikonRecipe {
  id: string;
  name: string;
  /** 创作者展示名，例如 Nikon、创作者昵称或「我」。 */
  creator: string;
  /** 'nikon' | 'mine' | 'other'，只用于角标。 */
  creatorKind: string;
  imageUrl: string;
  /** 列表接口里的简介；详情接口通常返回 outline，这里作为兜底。 */
  description: string;
  /** 详情接口的「色彩方案概要」。 */
  outline: string;
  /** 详情接口的「色彩方案详情」。 */
  detail: string;
  /** 详情接口的「备注」（创作者说明）。 */
  memo: string;
  /** 服务端的 public_date / registration_date / modifyDate，已格式化。 */
  dateText: string;
  /** 0 未知，2 Nikon 公共方案，3 已注册相机，4 已保存，5 其他。 */
  dataStatus: number;
  /** 已保存副本指向的公开方案 ID；公开方案本身为空。 */
  resourceId?: string;
  /** 服务端 createdBy：0 云创、1 NIS、2 公开方案。 */
  createdBy?: number;
  pictureControlName: string;
  /** 用于图片加载失败时的渐变占位色。 */
  colors: string[];
  /** 优化校准设定项目（对比度、饱和度、滤镜效果等）。 */
  settings: NikonRecipeSetting[];
  /** 灵活色彩的颜色调整项。 */
  colorSettings: NikonRecipeSetting[];
  /** 拍摄时的相机设置（曝光、白平衡、AF 等）。 */
  cameraSettings: NikonRecipeSetting[];
  /** 拍摄信息（机身、镜头、焦距、时间、地点）。 */
  shootingFields: NikonRecipeSetting[];
  /** 服务端给的分享短链；本地详情才有，公开方案为空时由客户端拼官网地址。 */
  shortUrl: string;
}

/** 「已保存」里的方案册。 */
export interface NikonRecipeBook {
  id: string;
  name: string;
  /** 1 表示公开，0 表示私有。 */
  publicSetting: number;
  count: number;
}

/** 一台相机；同时承载色彩方案槽位与首页相机信息。 */
export interface NikonCamera {
  deviceId: string;
  name: string;
  serialNo: string;
  imageUrl: string;
  /** '0' 未连接，'1' 已连接；其它值按未知处理。 */
  connectionState: string;
  firmwareVersion: string;
  firmwareLatest: string;
  /** 相机首页里的购买/注册信息，可空。 */
  purchaseDate: string;
  registrationDate: string;
  lastConnection: string;
  recipeIds: string[];
  /** 0 未发送，1 等待同步，2 已同步。 */
  syncStatus: number;
  syncDate: string;
}

/** 相机上的一个色彩方案槽位（9 个，按相机显示顺序）。 */
export interface NikonCameraSlot {
  index: number;
  recipe: NikonRecipe | null;
}

/** 登录方式。 */
export type NikonLoginMode = 'password' | 'sms';

/** 服务状态。 */
export type NikonCloudState = 'loggedOut' | 'loading' | 'ready';

/** 原始 token 响应。 */
export interface NikonTokenRaw {
  access_token?: string;
  refresh_token?: string;
  expires_in?: number;
  token_type?: string;
  id_token?: string;
  error?: string;
  error_description?: string;
}

/** userinfo 响应。 */
export interface NikonUserInfoRaw {
  guid?: string;
  sub?: string;
  name?: string;
  preferred_username?: string;
  email?: string;
  phone?: string;
  countryCode?: string;
  languageCode?: string;
  /** IR /info/userinfo 返回的尼康用户 ID，publicrecipe 路径要用它。 */
  nikonUserId?: string;
}

/** 图片字段。 */
export interface NikonImageRaw {
  url?: string;
  alt?: string;
}

/** /bff/recipe、/bff/recipe/published、/bff/recipe/camera 里的方案。 */
export interface NikonRecipeRaw {
  id?: string;
  name?: string;
  creator?: string | number;
  /** 灵感库/已保存返回 {url}，相机页返回的是 URL 字符串，两种都兼容。 */
  img?: NikonImageRaw | string;
  image?: NikonImageRaw;
  description?: string;
  caption?: string;
  comment?: string;
  /** 详情接口：色彩方案概要 / 详情 / 创作者备注。 */
  outline?: string;
  detail?: string;
  memo?: string;
  public_date?: string;
  registration_date?: string;
  creation_date?: string;
  modifying_date?: string;
  modifyDate?: string;
  data_status?: number;
  dataStatus?: number;
  resource_id?: string;
  resourceId?: string;
  created_by?: number;
  createdBy?: number;
  picture_controll_name?: string;
  pictureControlName?: string;
  picture_controll_based?: string;
  picture_controll_setting?: NikonRecipeParamRaw[];
  picture_controll_color_setting?: NikonRecipeParamRaw[];
  shooting_information?: NikonShootingInfoRaw;
  camera_setting?: NikonCameraSettingRaw;
  tag?: string;
  tags?: string[];
  /** 详情接口的官方短链。 */
  short_url?: string;
}

export interface NikonRecipeParamRaw {
  id?: string;
  name?: string;
  param?: string | number;
  phys?: string;
}

export interface NikonShootingInfoRaw {
  time?: string;
  location?: string;
  /** 详情接口用的是 place。 */
  place?: string;
  camera?: string;
  lens?: string;
  focal_length?: string;
  shutter_speed?: string;
  aperture?: string;
  iso?: string;
}

export interface NikonAfSettingRaw {
  af_mode?: string;
  af_priority?: string;
  af_area_mode?: string;
  object_recognition_preference?: string;
}

export interface NikonCameraSettingRaw {
  exposure_program?: string;
  iso_sensitivity?: string | number;
  shutter_speed?: string;
  aperture?: string;
  exposure_compensation?: string | number;
  af_setting?: NikonAfSettingRaw;
  active_d_lighting?: string | number;
  metering?: string | number;
  wb_setting?: string;
  beautiful_skin_effect?: string | number;
  character_impression_adjustment?: string | number;
  flash?: string | number;
}

export interface NikonBookRaw {
  id?: string;
  name?: string;
  label?: string;
  public_setting?: number;
  publicSetting?: number;
  publish?: boolean;
  count?: number;
}

export interface NikonCameraRaw {
  deviceId?: string;
  device_id?: string;
  name?: string;
  serial_no?: string;
  serialNo?: string;
  url?: string;
  image?: NikonImageRaw;
  recipeIds?: string[];
  recipe_ids?: string[];
  connection_state?: string;
  firmware?: NikonFirmwareRaw;
  purchase_date?: string;
  registration_date?: string;
  last_connection_time?: string;
  recipe?: boolean;
  num?: number;
  id?: number;
  pn?: string;
}

export interface NikonFirmwareRaw {
  version?: string;
  version_latest?: string;
}

export interface NikonSyncRaw {
  deviceId?: string;
  status?: number;
  date?: string;
}

export interface NikonRecipeIndexRaw {
  error_code?: string;
  authority?: number;
  isNew?: boolean;
  nis?: string;
  localRecipes?: NikonRecipeRaw[];
  books?: NikonBookRaw[];
  cameras?: NikonCameraRaw[];
}

export interface NikonPublishedRaw {
  error_code?: string;
  authority?: number;
  isNew?: boolean;
  recipes?: NikonRecipeRaw[];
  books?: NikonBookRaw[];
  short_url?: string;
}

export interface NikonCameraPageRaw {
  error_code?: string;
  authority?: number;
  isNew?: boolean;
  camera?: NikonCameraRaw[];
  recipe?: NikonRecipeRaw[];
  sync?: NikonSyncRaw[];
}

export interface NikonHomeRaw {
  error_code?: string;
  registered_nic?: boolean;
  camera?: NikonCameraRaw[];
  accessCode?: string;
  userRegistrationDate?: string;
}

/** GET /access_code 的响应：给相机输入的一次性访问码。 */
export interface NikonAccessCodeRaw {
  error_code?: string;
  access_code?: string;
  /** /bff/home 用的是驼峰。 */
  accessCode?: string;
}

/** POST /bff/recipe/detail 的响应。 */
export interface NikonRecipeDetailRaw {
  error_code?: string;
  authority?: number;
  isNew?: boolean;
  recipe?: NikonRecipeRaw;
  camera?: NikonCameraRaw[];
  short_url?: string;
  previous_recipe?: NikonRecipeRaw;
  next_recipe?: NikonRecipeRaw;
}

/** GET /publicrecipe/{userId}/{recipeId} 的响应（灵感库公开方案）。 */
export interface NikonReleasePictureControlRaw {
  settingName?: string;
  baseName?: string;
  effectLevel?: string;
  quickSharp?: string;
  sharpening?: string;
  middleRangeSharp?: string;
  clarity?: string;
  contrast?: string;
  brightness?: string;
  saturation?: string;
  hue?: string;
  filterEffect?: string;
  toning?: string;
  highlight?: string;
  shadow?: string;
  whiteLevel?: string;
  blackLevel?: string;
}

export interface NikonReleaseExifRaw {
  model?: string;
  dateTimeOriginal?: string;
  exposureTime?: string;
  fNumber?: string;
  exposureProgram?: string;
  iso?: string;
  exposureBiasValue?: string;
  meteringMode?: string;
  focalLength?: string;
  exposureMode?: string;
  whiteBalance?: string;
  lensModel?: string;
  focusMode?: string;
  activeDLighting?: string;
  skinSoftening?: string;
  portraitImpressionBalance?: string;
  afSubjectDetection?: string;
  afPrioritySelection?: string;
  afAreaMode?: string;
  shutterSpeed?: string;
  aperture?: string;
}

export interface NikonReleaseDetailRaw {
  error_code?: string;
  id?: string;
  name?: string;
  thumbnail?: string;
  recipeOutline?: string;
  recipeDetail?: string;
  recipeMemo?: string;
  creatorName?: string;
  publicDate?: string;
  created?: string;
  camera?: string;
  lens?: string;
  shootingDate?: string;
  shootingLocation?: string;
  exif?: NikonReleaseExifRaw;
  pictureControlName?: string;
  pictureControl?: NikonReleasePictureControlRaw;
  pictureControlSetting?: Record<string, string>;
  pictureControlColorSetting?: Record<string, string>;
  previous_recipe?: NikonReleaseDetailRaw;
  next_recipe?: NikonReleaseDetailRaw;
}
