//
//  Device.swift
//  SwiftDdit
//
//  Created by Antigravity on 31/05/2026.
//

import SwiftUI

public enum Device {
    public static var isIPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }
    
    public static var isIPhone: Bool {
        UIDevice.current.userInterfaceIdiom == .phone
    }
}

extension View {
    var isIPad: Bool { Device.isIPad }
    var isIPhone: Bool { Device.isIPhone }
}
