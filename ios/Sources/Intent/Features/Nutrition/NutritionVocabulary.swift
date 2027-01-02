import Foundation
import IntentAPI

/// Words the Nutrition dictation box should expect, handed to the speech recognizer as
/// `contextualStrings` so it leans towards food names over sound-alikes ("feta", not
/// "theater"; "quinoa", not "keen wah").
///
/// Two layers: every food the app itself uses (the server's ingredient table and meal
/// library, artifacts/api-server/src/lib/nutrition), plus foods people commonly dictate
/// that recognizers tend to mishear. On top of that, `words(for:)` adds whatever is on
/// today's screen, so a food added to the server later is covered without an app update.
///
/// Keep this in step with ingredients.ts and mealLibrary.ts when foods are added there.
/// Apple suggests keeping contextual strings to around a hundred phrases: prefer adding
/// words that actually get misheard over padding the list.
enum NutritionVocabulary {
    /// Every ingredient and meal name the app's meal library uses.
    static let appFoods: [String] = [
        // Ingredients (ingredients.ts)
        "oats", "whey protein", "whey", "blueberries", "peanut butter", "eggs",
        "sourdough", "sourdough bread", "avocado", "Greek yogurt", "granola", "honey",
        "banana", "milk", "chicken breast", "salmon", "beef mince", "mince", "tuna",
        "tofu", "cottage cheese", "feta", "protein bar", "jasmine rice", "rice",
        "pasta", "potatoes", "quinoa", "tortilla", "rice cakes", "apple", "broccoli",
        "mixed vegetables", "veg", "tomato sauce", "almonds", "olive oil", "egg whites",
        "cream of rice", "semolina", "strawberries", "wholegrain bread", "ground beef",
        "beef strips", "ground turkey", "sliced turkey", "sweet potato", "burger bun",
        "black beans", "kidney beans", "sweetcorn", "crushed tomatoes", "salad",
        // Meal options (mealLibrary.ts)
        "oats and berries", "protein pancakes", "overnight oats", "eggs on toast",
        "yogurt bowl", "chicken and rice", "beef and rice", "chicken and potatoes",
        "burrito bowl", "chicken pasta", "beef chili", "beef tacos", "tuna pasta",
        "turkey bagel", "salmon and potatoes", "tofu quinoa bowl", "chicken stir-fry",
    ]

    /// Foods outside the library that people log by voice and recognizers often get wrong.
    static let commonFoods: [String] = [
        "halloumi", "mozzarella", "parmesan", "skyr", "quark", "kvarg", "hummus",
        "tzatziki", "falafel", "edamame", "gnocchi", "risotto", "couscous", "bulgur",
        "lentils", "chickpeas", "kebab", "gyro", "burrito", "quesadilla", "sushi",
        "poke bowl", "ramen", "pho", "pad thai", "teriyaki", "kimchi", "bagel",
        "croissant", "ciabatta", "brioche", "pancakes", "porridge", "muesli",
        "kefir", "smoothie", "protein shake", "casein", "creatine", "matcha",
        "latte", "cappuccino", "espresso", "kombucha", "Coke Zero", "Pepsi Max",
        "cashews", "pistachios", "walnuts", "chia seeds", "flaxseed", "pesto",
        "aioli", "guacamole", "salsa", "sriracha", "mayo", "ketchup", "fries",
        "chorizo", "prosciutto", "bresaola", "steak", "pork tenderloin", "shrimp",
        "prawns", "cod", "mackerel", "turkey", "zucchini", "courgette", "asparagus",
        "spinach", "kale", "cucumber", "bell pepper", "mango", "pineapple", "kiwi",
    ]

    static var baseline: [String] { appFoods + commonFoods }

    /// The baseline plus the food and meal names on today's Nutrition screen, without
    /// duplicates. Server names like "Jasmine rice, dry" or "Milk 1.5%" are cut back to
    /// the words someone would say ("Jasmine rice", "Milk").
    static func words(for day: IntentSchemas.NutritionDay?) -> [String] {
        var onScreen: [String] = []
        if let day {
            for meal in day.meals {
                for option in meal.options + (meal.more ?? []) + (meal.basics ?? []) {
                    onScreen.append(option.name)
                    onScreen.append(contentsOf: option.foods.map(\.name))
                }
            }
            for entry in day.entries {
                onScreen.append(entry.label)
                onScreen.append(contentsOf: entry.foods.map(\.name))
            }
        }
        var seen = Set<String>()
        return (baseline + onScreen.map(spoken)).filter { word in
            !word.isEmpty && seen.insert(word.lowercased()).inserted
        }
    }

    /// "Jasmine rice, dry" -> "Jasmine rice"; "Greek yogurt 0%" -> "Greek yogurt";
    /// "− ½ rice" -> "rice". Keeps the words, drops amounts and qualifiers.
    static func spoken(_ name: String) -> String {
        let s = name.components(separatedBy: ",")[0]
            .replacingOccurrences(of: #"[0-9.,½¼¾%+−\-]+"#, with: " ", options: .regularExpression)
        return s.split(separator: " ").joined(separator: " ")
    }
}
