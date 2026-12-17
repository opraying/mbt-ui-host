///|
/// `ios={…}` platform props of `UiKitSystem` / `verx/native` text fields
/// (wire names from `@UiKitSpec.native_platform_props`).

///|
/// `UITextContentType` value for a camelCase name (`"oneTimeCode"`), read
/// from the framework constant; an unknown name is passed through as the raw
/// value.
fn uikit_text_content_type(name : String) -> String {
  let v : String? = match name {
    "username" => @UIKit.ui_text_content_type_username()
    "password" => @UIKit.ui_text_content_type_password()
    "newPassword" => @UIKit.ui_text_content_type_new_password()
    "oneTimeCode" => @UIKit.ui_text_content_type_one_time_code()
    "emailAddress" => @UIKit.ui_text_content_type_email_address()
    "telephoneNumber" => @UIKit.ui_text_content_type_telephone_number()
    "name" => @UIKit.ui_text_content_type_name()
    "givenName" => @UIKit.ui_text_content_type_given_name()
    "familyName" => @UIKit.ui_text_content_type_family_name()
    "nickname" => @UIKit.ui_text_content_type_nickname()
    "organizationName" => @UIKit.ui_text_content_type_organization_name()
    "jobTitle" => @UIKit.ui_text_content_type_job_title()
    "url" | "URL" => @UIKit.ui_text_content_type_url()
    "fullStreetAddress" => @UIKit.ui_text_content_type_full_street_address()
    "addressCity" => @UIKit.ui_text_content_type_address_city()
    "addressState" => @UIKit.ui_text_content_type_address_state()
    "postalCode" => @UIKit.ui_text_content_type_postal_code()
    "countryName" => @UIKit.ui_text_content_type_country_name()
    "location" => @UIKit.ui_text_content_type_location()
    "creditCardNumber" => @UIKit.ui_text_content_type_credit_card_number()
    "creditCardSecurityCode" =>
      @UIKit.ui_text_content_type_credit_card_security_code()
    "creditCardExpiration" =>
      @UIKit.ui_text_content_type_credit_card_expiration()
    "birthdate" => @UIKit.ui_text_content_type_birthdate()
    _ => None
  }
  v.unwrap_or(name)
}

///|
fn uikit_keyboard_type(name : String) -> @UIKit.UIKeyboardType {
  match name {
    "email" => @UIKit.UIKeyboardType::email_address()
    "number" => @UIKit.UIKeyboardType::number_pad()
    "decimal" => @UIKit.UIKeyboardType::decimal_pad()
    "phone" => @UIKit.UIKeyboardType::phone_pad()
    "url" => @UIKit.UIKeyboardType::url()
    _ => @UIKit.UIKeyboardType::default()
  }
}

///|
/// Apply an `ios*` text field prop; `false` when `key` is not one.
fn apply_ios_text_field_prop(
  tf : @UIKit.UITextField,
  key : String,
  raw : String,
) -> Bool {
  let traits = @UIKit.UITextInputTraits::from_object(tf.as_object())
  match key {
    "iosTextContentType" => {
      traits.set_text_content_type(uikit_text_content_type(raw))
      true
    }
    "iosKeyboardType" => {
      traits.set_keyboard_type(uikit_keyboard_type(raw))
      // A focused field only picks the new layout up on reload.
      tf.as_uiresponder().reload_input_views()
      true
    }
    _ => false
  }
}
