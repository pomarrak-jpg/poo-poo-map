import Foundation
import Supabase

let supabase = SupabaseClient(
    supabaseURL: URL(string: Secrets.supabaseURL)!,
    supabaseKey: Secrets.supabaseAnonKey
)

/// Storage bucket that holds post photos (see supabase/schema.sql).
let photosBucket = "photos"
