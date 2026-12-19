/* 
    Copyright (C) 2025  Serge Alagon

    This program is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with this program.  If not, see <https://www.gnu.org/licenses/>. 
*/

#import "CustomToastView.h"
#import <math.h>

static const CGFloat kToastHorizontalPadding = 16.0;
static const CGFloat kToastVerticalPadding = 10.0;
static const CGFloat kToastIconSize = 24.0;
static const CGFloat kToastIconTextSpacing = 8.0;
static const CGFloat kToastMinHeight = 52.0;
static const CGFloat kToastScreenMargin = 16.0;
static const CGFloat kToastTopMargin = 8.0;

@interface CustomToastView ()
@property (nonatomic, strong) UIView *containerView;
@property (nonatomic, strong) UIStackView *hStack; 
@property (nonatomic, strong) UIStackView *vStack;
@property (nonatomic, strong) NSLayoutConstraint *maxWidthConstraint;
@property (nonatomic, strong) NSLayoutConstraint *contentWidthConstraint;
@end

@implementation CustomToastView

-(instancetype)initWithTitle:(NSString *)title subtitle:(NSString *)subtitle icon:(UIImage *)icon autoHide:(int)seconds {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.backgroundColor = [UIColor clearColor];

        self.containerView = [[UIView alloc] init];
        self.containerView.backgroundColor = [UIColor colorWithRed:0.125 green:0.125 blue:0.125 alpha:1.0];
        self.containerView.layer.cornerRadius = 25;
        self.containerView.layer.masksToBounds = YES;
        self.containerView.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:self.containerView];

        self.layer.shadowColor = [UIColor blackColor].CGColor;
        self.layer.shadowOpacity = 0.18;
        self.layer.shadowOffset = CGSizeMake(0, 8);
        self.layer.shadowRadius = 10;

        self.hStack = [[UIStackView alloc] init];
        self.hStack.axis = UILayoutConstraintAxisHorizontal;
        self.hStack.alignment = UIStackViewAlignmentCenter;
        self.hStack.distribution = UIStackViewDistributionFill;
        self.hStack.spacing = kToastIconTextSpacing;
        self.hStack.translatesAutoresizingMaskIntoConstraints = NO;
        [self.containerView addSubview:self.hStack];

        if (icon) {
            UIImageView *iconView = [[UIImageView alloc] initWithImage:icon];
            iconView.contentMode = UIViewContentModeScaleAspectFit;
            iconView.translatesAutoresizingMaskIntoConstraints = NO;
            [iconView setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
            [iconView setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
            [self.hStack addArrangedSubview:iconView];
            
            [NSLayoutConstraint activateConstraints:@[
                [iconView.widthAnchor constraintEqualToConstant:kToastIconSize],
                [iconView.heightAnchor constraintEqualToConstant:kToastIconSize]
            ]];
        }

        self.vStack = [[UIStackView alloc] init];
        self.vStack.axis = UILayoutConstraintAxisVertical;
        self.vStack.alignment = UIStackViewAlignmentCenter;
        self.vStack.distribution = UIStackViewDistributionFill;
        self.vStack.spacing = 1.0;
        self.vStack.translatesAutoresizingMaskIntoConstraints = NO;
        [self.vStack setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [self.vStack setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [self.hStack addArrangedSubview:self.vStack];

        UILabel *titleLabel = [[UILabel alloc] init];
        titleLabel.textColor = [UIColor whiteColor];
        titleLabel.font = [UIFont boldSystemFontOfSize:12];
        titleLabel.textAlignment = NSTextAlignmentCenter;
        titleLabel.text = title;
        titleLabel.numberOfLines = 1;
        titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        titleLabel.adjustsFontSizeToFitWidth = YES;
        titleLabel.minimumScaleFactor = 0.75;
        titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [titleLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [self.vStack addArrangedSubview:titleLabel];
        self.titleLabel = titleLabel;

        UILabel *subtitleLabel = [[UILabel alloc] init];
        subtitleLabel.textColor = [UIColor lightGrayColor];
        subtitleLabel.font = [UIFont boldSystemFontOfSize:12];
        subtitleLabel.textAlignment = NSTextAlignmentCenter;
        subtitleLabel.text = subtitle;
        subtitleLabel.numberOfLines = 1;
        subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        subtitleLabel.adjustsFontSizeToFitWidth = YES;
        subtitleLabel.minimumScaleFactor = 0.75;
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [subtitleLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [self.vStack addArrangedSubview:subtitleLabel];
        self.subtitleLabel = subtitleLabel;

        [NSLayoutConstraint activateConstraints:@[
            [self.containerView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
            [self.containerView.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
            [self.containerView.topAnchor constraintEqualToAnchor:self.topAnchor],
            [self.containerView.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],

            [self.hStack.centerXAnchor constraintEqualToAnchor:self.containerView.centerXAnchor],
            [self.hStack.centerYAnchor constraintEqualToAnchor:self.containerView.centerYAnchor],
            [self.hStack.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.containerView.leadingAnchor constant:kToastHorizontalPadding],
            [self.hStack.trailingAnchor constraintLessThanOrEqualToAnchor:self.containerView.trailingAnchor constant:-kToastHorizontalPadding],
            [self.hStack.topAnchor constraintGreaterThanOrEqualToAnchor:self.containerView.topAnchor constant:kToastVerticalPadding],
            [self.hStack.bottomAnchor constraintLessThanOrEqualToAnchor:self.containerView.bottomAnchor constant:-kToastVerticalPadding],

            [self.heightAnchor constraintGreaterThanOrEqualToConstant:kToastMinHeight]
        ]];

        self.contentWidthConstraint = [self.widthAnchor constraintEqualToConstant:self.intrinsicContentSize.width];
        self.contentWidthConstraint.priority = UILayoutPriorityDefaultHigh;
        self.contentWidthConstraint.active = YES;

        [self setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [self setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];

        if (seconds > 0) {
            [self hideAfter:seconds];
        }
    }
    return self;
}

-(CGSize)intrinsicContentSize {
    CGSize titleSize = [self.titleLabel sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)];
    CGSize subtitleSize = [self.subtitleLabel sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)];
    CGFloat textWidth = MAX(titleSize.width, subtitleSize.width);
    CGFloat textHeight = titleSize.height + subtitleSize.height + self.vStack.spacing;
    CGFloat width = (kToastHorizontalPadding * 2.0) + textWidth;
    CGFloat contentHeight = textHeight;

    if (self.hStack.arrangedSubviews.count > 1) {
        width += kToastIconSize + kToastIconTextSpacing;
        contentHeight = MAX(contentHeight, kToastIconSize);
    }

    CGFloat height = MAX(kToastMinHeight, contentHeight + (kToastVerticalPadding * 2.0));
    return CGSizeMake(ceil(width), ceil(height));
}

-(void)layoutSubviews {
    [super layoutSubviews];
    if (self.superview) {
        [self updateMaxWidthForSuperview:self.superview];
    }
    self.containerView.layer.cornerRadius = CGRectGetHeight(self.containerView.bounds) / 2.0;
    self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:self.containerView.layer.cornerRadius].CGPath;
}

+(void)removeExistingToastsFromView:(UIView *)view {
    if (!view) return;
    for (UIView *subview in [view.subviews copy]) {
        if ([NSStringFromClass(subview.class) isEqualToString:@"CustomToastView"]) {
            [subview.layer removeAllAnimations];
            [subview removeFromSuperview];
        }
    }
}

-(void)updateMaxWidthForSuperview:(UIView *)superview {
    if (!superview) return;

    UIEdgeInsets insets = superview.safeAreaInsets;
    CGFloat available = CGRectGetWidth(superview.bounds) - insets.left - insets.right - (kToastScreenMargin * 2.0);
    available = MAX(available, 120.0);

    if (self.maxWidthConstraint) {
        if (fabs(self.maxWidthConstraint.constant - available) > 0.5) {
            self.maxWidthConstraint.constant = available;
        }
    } else {
        self.maxWidthConstraint = [self.widthAnchor constraintLessThanOrEqualToConstant:available];
        self.maxWidthConstraint.active = YES;
    }

    CGFloat contentWidth = MIN(self.intrinsicContentSize.width, available);
    if (self.contentWidthConstraint && fabs(self.contentWidthConstraint.constant - contentWidth) > 0.5) {
        self.contentWidthConstraint.constant = contentWidth;
    }
}

-(void)presentToastInViewController:(UIViewController *)viewController {
    if (!viewController) return;

    [[self class] removeExistingToastsFromView:viewController.view];

    [viewController.view addSubview:self];
    
    self.translatesAutoresizingMaskIntoConstraints = NO;
    [self updateMaxWidthForSuperview:viewController.view];
    
    UILayoutGuide *safeArea = viewController.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.centerXAnchor constraintEqualToAnchor:viewController.view.centerXAnchor],
        [self.topAnchor constraintEqualToAnchor:safeArea.topAnchor constant:kToastTopMargin],
        [self.leadingAnchor constraintGreaterThanOrEqualToAnchor:safeArea.leadingAnchor constant:kToastScreenMargin],
        [self.trailingAnchor constraintLessThanOrEqualToAnchor:safeArea.trailingAnchor constant:-kToastScreenMargin]
    ]];
    
    [viewController.view layoutIfNeeded];
    [self invalidateIntrinsicContentSize];
    [viewController.view layoutIfNeeded];
    
    self.alpha = 0;
    self.transform = CGAffineTransformMakeTranslation(0, -CGRectGetHeight(self.bounds) - 12.0);
    
    [UIView animateWithDuration:0.3 animations:^{
        self.alpha = 1;
        self.transform = CGAffineTransformIdentity;
    }];
}

-(void)hideWithAnimation {
    [self.layer removeAllAnimations];
    [UIView animateWithDuration:0.2 animations:^{
        self.alpha = 0;
        self.transform = CGAffineTransformMakeTranslation(0, -CGRectGetHeight(self.bounds) - 30.0);
    } completion:^(BOOL finished) {
        [self removeFromSuperview];
    }];
}

-(void)hideAfter:(NSTimeInterval)time {
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(time * NSEC_PER_SEC)), 
        dispatch_get_main_queue(), ^{
        CustomToastView *strongSelf = weakSelf;
        if (!strongSelf || !strongSelf.superview) return;
        [strongSelf hideWithAnimation];
    });
}
@end
