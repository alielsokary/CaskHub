//
//  LibraryEmptyStateView.swift
//  CaskHub
//
//  Created by Ali Elsokary on 11/11/2026.
//

import SwiftUI

struct LibraryEmptyStateView<Actions: View>: View {
    let icon: String
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: CHSpace.s3) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(Color.chTextBrand)
                .frame(width: 72, height: 72)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.chSurfaceWell))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.chHairline, lineWidth: 1))
            Text(title)
                .font(CHType.section)
                .foregroundStyle(Color.chTextTitle)
            Text(message)
                .font(CHType.body)
                .foregroundStyle(Color.chTextBody)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
            actions
        }
        .padding(CHSpace.s4)
        .frame(maxWidth: .infinity, minHeight: 420)
    }
}
