export default class CONSTANT {
  public static URL_PREFIX: string = process.env.NEXT_PUBLIC_URL_PREFIX ?? "";
  public static BASE_PATH: string = CONSTANT.URL_PREFIX + "/ui";

  public static KIOSK_MODE_SECRET_PLACEHOLDER = "YOUR_SECRET_KEY";

  public static WEEK_START_DAYS = [6, 0, 1]; // start with Saturday (6)
}
