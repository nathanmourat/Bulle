import Foundation
// Groupes de réglages encore vides : chacun part d'ici quand son thème est écrit.
let safetyOptions = OptGroup(name: "Fiabilité et vie privée", symbol: "lock.shield", list: [])
let captureOptions = OptGroup(name: "Captures", symbol: "camera.viewfinder", list: [])
let autoOptions = OptGroup(name: "Automatisation", symbol: "bolt", list: [])
let messageOptions = OptGroup(name: "Messages de Bulle", symbol: "bubble.left", list: [])
let accessOptions = OptGroup(name: "Accessibilité et langue", symbol: "accessibility", list: [])
let labOptions = OptGroup(name: "Mesures et essais", symbol: "gauge", list: [])
