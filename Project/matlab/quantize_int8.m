% quantize_int8.m -- float MLP -> int8 integer model (the hardware reference)
load('mlp_float.mat');                 % W1 b1 W2 b2 (float)
load('mnist14.mat');                   % Xtr Ytr Xte Yte (uint8)
yte = double(Yte)+1;

% --- inputs: 0..127 -------------------------------------------------------
sx   = 1/127;
Xq_tr = round(double(Xtr)/255*127);
Xq_te = round(double(Xte)/255*127);

% --- layer 1 --------------------------------------------------------------
sw1 = max(abs(W1(:)))/127;
W1q = max(min(round(W1/sw1),127),-127);
b1q = round(b1/(sw1*sx));

% pick the shift from the training data (99.9th percentile of the ReLU output)
acc1_tr = W1q*Xq_tr' + b1q;
v  = sort(max(acc1_tr(:),0));
m1 = v(round(0.999*numel(v)));
sh1 = max(1, ceil(log2(m1/127)));
sa1 = sw1*sx*2^sh1;                    % real value of one activation step

% --- layer 2 --------------------------------------------------------------
sw2 = max(abs(W2(:)))/127;
W2q = max(min(round(W2/sw2),127),-127);
b2q = round(b2/(sw2*sa1));

% --- run the integer model on the test set --------------------------------
acc1 = W1q*Xq_te' + b1q;
a1   = min(127, floor((max(acc1,0) + 2^(sh1-1)) / 2^sh1));
acc2 = W2q*a1 + b2q;
[~,pred] = max(acc2,[],1);
acc_int8 = mean(pred(:) == yte);

% --- report ---------------------------------------------------------------
bits1 = ceil(log2(max(abs(acc1(:)))+1))+1;
bits2 = ceil(log2(max(abs(acc2(:)))+1))+1;
fprintf('float accuracy : %.2f %%\n', 100*acc);
fprintf('int8  accuracy : %.2f %%\n', 100*acc_int8);
fprintf('shift sh1      : %d\n', sh1);
fprintf('acc1 needs %d bits, acc2 needs %d bits\n', bits1, bits2);
fprintf('W1q range [%d, %d], W2q range [%d, %d]\n', min(W1q(:)),max(W1q(:)),min(W2q(:)),max(W2q(:)));

save('mlp_int8.mat','W1q','b1q','W2q','b2q','sh1');

figure('Name','float vs int8');
bar([100*acc 100*acc_int8]); set(gca,'XTickLabel',{'float','int8'});
ylim([90 100]); ylabel('test accuracy (%)'); grid on;
title('Accuracy before and after int8 conversion');
if ~isfolder('../docs/figures'), mkdir('../docs/figures'); end
exportgraphics(gcf,'../docs/figures/float_vs_int8.png','Resolution',200,'BackgroundColor','white');
drawnow; figure(gcf);