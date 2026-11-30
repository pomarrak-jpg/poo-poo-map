import Foundation
import Supabase

/// App Group shared by the app and the home screen widget.
let appGroupID = "group.com.pomarrak.poopmap"

/// Storage bucket that holds poop photos (see supabase/schema.sql).
let photosBucket = "photos"

/// One client for the app and the widget. The login is saved in a keychain
/// group both can read, so the widget can load friends' posts on its own.
let supabase = SupabaseClient(
    supabaseURL: URL(string: Secrets.supabaseURL)!,
    supabaseKey: Secrets.supabaseAnonKey,
    options: SupabaseClientOptions(
        auth: .init(storage: KeychainLocalStorage(service: "poopmap.auth", accessGroup: appGroupID))
    )
)
