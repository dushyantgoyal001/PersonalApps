import Foundation

enum Seed {
    private static func lift(_ n: String, _ s: Int, _ r: Int, _ kg: Double) -> TemplateEx {
        TemplateEx(name: n, sets: s, reps: r, kg: kg)
    }
    private static func hold(_ n: String, _ s: Int, _ sec: Int) -> TemplateEx {
        TemplateEx(name: n, sets: s, reps: sec, kg: 0, timed: true)
    }

    static func templates() -> [Template] {
        [
            Template(id: "push", name: "Push", exercises: [
                lift("Barbell Bench Press", 3, 6, 85), lift("Incline Dumbbell Press", 3, 8, 30),
                lift("Standing Dumbbell Overhead Press", 3, 8, 20), lift("Cable Lateral Raise", 3, 12, 10),
                lift("Rope Tricep Pushdown", 3, 10, 25), lift("Hanging Leg Raise", 3, 10, 0)],
                stretchID: "stretch-push", order: 0),
            Template(id: "pull", name: "Pull", exercises: [
                lift("Bent-Over Barbell Row", 3, 8, 70), lift("Wide-Grip Lat Pulldown", 3, 10, 65),
                lift("Chest-Supported Row", 3, 10, 45), lift("Reverse Pec Deck", 3, 12, 35),
                lift("EZ-Bar Curl", 3, 8, 30), lift("Hammer Curl", 2, 10, 16)],
                stretchID: "stretch-pull", order: 1),
            Template(id: "legs", name: "Legs", exercises: [
                lift("Barbell Back Squat", 3, 6, 105), lift("Leg Press", 3, 10, 180),
                lift("Seated Leg Curl", 3, 10, 45), lift("Standing Calf Raise", 3, 10, 80),
                lift("Weighted Cable Crunch", 3, 12, 35)],
                stretchID: "stretch-legs", order: 2),
            Template(id: "upper", name: "Upper Body", exercises: [
                lift("Weighted Pull-Up", 3, 6, 5), lift("Incline Barbell Press", 3, 8, 70),
                lift("Seated Cable Row", 3, 10, 65), lift("Cable Chest Fly", 3, 12, 20),
                lift("Dumbbell Lateral Raise", 3, 12, 12), lift("Overhead Cable Tricep Extension", 3, 10, 25),
                lift("Incline Dumbbell Curl", 3, 10, 14)],
                stretchID: "stretch-push", order: 3),
            Template(id: "lower", name: "Lower Body", exercises: [
                lift("Romanian Deadlift", 3, 8, 100), lift("Bulgarian Split Squat", 3, 8, 24),
                lift("Leg Extension", 3, 12, 55), lift("Seated Calf Raise", 3, 12, 40),
                lift("Ab Wheel Rollout", 3, 8, 0)],
                stretchID: "stretch-legs", order: 4),
            Template(id: "stretch", name: "Stretch", exercises: [
                hold("Cat-Cow Spinal Flow", 1, 120), hold("World's Greatest Stretch", 1, 180),
                hold("Child's Pose with Lateral Reach", 1, 180), hold("90/90 Hip Stretch", 1, 180),
                hold("Seated Hamstring & Calf Stretch", 1, 120),
                hold("Supine Floor Chest Opener + Spinal Twist", 1, 120)], order: 5),
            Template(id: "yoga", name: "Yoga", exercises: [
                hold("Vinyasa Sun Salutation Flow", 1, 300), hold("Warrior II → Extended Side Angle", 1, 180),
                hold("Half-Moon Balance", 1, 60), hold("Crow Pose (Bakasana) Practice", 3, 15),
                hold("Pigeon Pose", 1, 120), hold("Supine Spinal Twist", 1, 120)], order: 6),
            Template(id: "cali", name: "Calisthenics", exercises: [
                hold("L-Sit Holds", 4, 15), lift("Pull-Up Ladder (3-2-1 Cluster)", 3, 6, 0),
                lift("Archer Push-Ups", 3, 5, 0), lift("Tempo Pistol Squats", 3, 4, 0),
                hold("Hollow Body Hold", 3, 35)], order: 7),
            Template(id: "stretch-push", name: "Stretch", exercises: [
                hold("Doorway Pec & Anterior Delt Stretch", 2, 45), hold("Overhead Tricep & Lat Bench Stretch", 2, 60),
                hold("Cross-Body Posterior Delt Stretch", 2, 45), hold("Wall Bicep & Forearm Stretch", 2, 45),
                hold("Cobra / Abdominal Wall Stretch", 2, 45), hold("Supine Spinal Twist", 1, 60)], hidden: true),
            Template(id: "stretch-pull", name: "Stretch", exercises: [
                hold("Child's Pose with Lateral Lat Reach", 2, 45), hold("Dead Hang from Pull-Up Bar", 3, 30),
                hold("Thread-the-Needle Thoracic Rotation", 2, 45), hold("Wall Bicep & Brachialis Stretch", 2, 45),
                hold("Upper Trap & Levator Scapulae Neck Stretch", 2, 45)], hidden: true),
            Template(id: "stretch-legs", name: "Stretch", exercises: [
                hold("Couch Stretch (Quads & Hip Flexors)", 2, 45), hold("Seated Single-Leg Hamstring Stretch", 2, 45),
                hold("90/90 Hip Switch & Piriformis Lean", 2, 45), hold("Frog Stretch (Adductors)", 2, 60),
                hold("Wall-Assisted Calf & Soleus Stretch", 2, 45)], hidden: true),
        ]
    }
}
